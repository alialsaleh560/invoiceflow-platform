"""invoiceflow worker: reads jobs from SQS, checks the invoice file, writes a report."""
import csv
import io
import json
import logging
import os
import signal
import statistics
import sys
from datetime import date

import boto3
import psycopg

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
log = logging.getLogger("worker")

REGION = os.environ.get("AWS_REGION", "eu-central-1")
QUEUE_URL = os.environ.get("QUEUE_URL", "")
BUCKET = os.environ.get("BUCKET_NAME", "")
DB_HOST = os.environ.get("DB_HOST", "")
DB_NAME = os.environ.get("DB_NAME", "invoiceflow")
DB_SECRET_ARN = os.environ.get("DB_SECRET_ARN", "")
MAX_ATTEMPTS = 3  # must match maxReceiveCount on the queue's redrive policy

REQUIRED_COLUMNS = ["invoice_id", "supplier", "date", "amount"]


class BadFile(Exception):
    """The uploaded file itself is wrong. Retrying will never fix it."""

sqs = boto3.client("sqs", region_name=REGION)
s3 = boto3.client("s3", region_name=REGION)
secrets = boto3.client("secretsmanager", region_name=REGION)


def db():
    secret = json.loads(secrets.get_secret_value(SecretId=DB_SECRET_ARN)["SecretString"])
    return psycopg.connect(
        host=DB_HOST,
        dbname=DB_NAME,
        user=secret["username"],
        password=secret["password"],
        sslmode="require",
        connect_timeout=5,
    )


# ---------- business logic (no AWS needed, easy to test) ----------

def process_csv(text):
    """Check every row, total valid amounts per supplier, and flag unusual amounts."""
    reader = csv.DictReader(io.StringIO(text))
    missing = [c for c in REQUIRED_COLUMNS if c not in (reader.fieldnames or [])]
    if missing:
        raise BadFile(f"missing columns: {', '.join(missing)}")

    valid, invalid, seen = [], [], set()
    for line, row in enumerate(reader, start=2):
        problem = None
        try:
            amount = float(row["amount"])
            date.fromisoformat(row["date"])
        except ValueError:
            problem = "bad amount or date"
        else:
            if not row["supplier"].strip():
                problem = "missing supplier"
            elif row["invoice_id"] in seen:
                problem = "duplicate invoice_id"
            elif amount <= 0:
                problem = "amount must be positive"
        seen.add(row["invoice_id"])

        if problem:
            invalid.append({**row, "line": line, "problem": problem})
        else:
            valid.append({**row, "amount": amount})

    totals = {}
    for r in valid:
        totals[r["supplier"]] = round(totals.get(r["supplier"], 0) + r["amount"], 2)

    flagged = []
    if valid:
        median = statistics.median(r["amount"] for r in valid)
        flagged = [r for r in valid if r["amount"] > 10 * median]

    return valid, invalid, flagged, totals


def build_report(valid, invalid, flagged):
    flagged_ids = {r["invoice_id"] for r in flagged}
    out = io.StringIO()
    writer = csv.writer(out)
    writer.writerow(["invoice_id", "supplier", "date", "amount", "result", "note"])
    for r in valid:
        if r["invoice_id"] in flagged_ids:
            writer.writerow([r["invoice_id"], r["supplier"], r["date"], r["amount"], "flagged",
                             "more than 10x the median amount"])
        else:
            writer.writerow([r["invoice_id"], r["supplier"], r["date"], r["amount"], "ok", ""])
    for r in invalid:
        writer.writerow([r.get("invoice_id"), r.get("supplier"), r.get("date"), r.get("amount"),
                         "invalid", f"line {r['line']}: {r['problem']}"])
    return out.getvalue()


def summarize(valid, invalid, flagged, totals):
    return {
        "rows": len(valid) + len(invalid),
        "valid": len(valid),
        "invalid": len(invalid),
        "flagged": len(flagged),
        "totals_by_supplier": totals,
    }


# ---------- queue handling ----------

def job_ids_in(message):
    body = json.loads(message["Body"])
    for record in body.get("Records", []):
        key = record["s3"]["object"]["key"]  # uploads/<job id>.csv
        yield key, key.split("/")[-1].removesuffix(".csv")


def handle(message):
    body = json.loads(message["Body"])
    if body.get("Event") == "s3:TestEvent":  # S3 sends this once when notifications are set up
        return

    for key, job_id in job_ids_in(message):
        with db() as conn:
            row = conn.execute("SELECT status FROM jobs WHERE id = %s::uuid", (job_id,)).fetchone()
            if row is None:
                log.warning("no job for %s, skipping", key)
                continue
            if row[0] == "DONE":  # SQS can deliver a message more than once
                log.info("job %s already done, skipping", job_id)
                continue
            conn.execute("UPDATE jobs SET status = 'PROCESSING' WHERE id = %s::uuid", (job_id,))

        raw = s3.get_object(Bucket=BUCKET, Key=key)["Body"].read()
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            raise BadFile("the file is not UTF-8 text. Is it really a CSV?")
        valid, invalid, flagged, totals = process_csv(text)

        s3.put_object(
            Bucket=BUCKET,
            Key=f"reports/{job_id}.csv",
            Body=build_report(valid, invalid, flagged).encode("utf-8"),
            ContentType="text/csv",
        )
        summary = summarize(valid, invalid, flagged, totals)
        with db() as conn:
            conn.execute(
                "UPDATE jobs SET status = 'DONE', summary = %s, finished_at = now() WHERE id = %s::uuid",
                (json.dumps(summary), job_id),
            )
        log.info("job %s done: %s", job_id, summary)


def mark_failed(message, error):
    """Mark the message's jobs as FAILED. Returns False if the database could not be updated."""
    try:
        with db() as conn:
            for _, job_id in job_ids_in(message):
                conn.execute(
                    "UPDATE jobs SET status = 'FAILED', error = %s, finished_at = now() WHERE id = %s::uuid",
                    (error[:500], job_id),
                )
        return True
    except Exception:
        log.exception("could not mark job as failed")
        return False


running = True


def stop(*_):
    """ECS sends SIGTERM before stopping a task. Finish the current message, then exit."""
    global running
    running = False
    log.info("stop requested, finishing current message")


def main():
    signal.signal(signal.SIGTERM, stop)
    log.info("worker started, polling %s", QUEUE_URL)
    while running:
        response = sqs.receive_message(
            QueueUrl=QUEUE_URL,
            MaxNumberOfMessages=1,
            WaitTimeSeconds=20,  # long polling: wait up to 20s for a message instead of asking constantly
            AttributeNames=["ApproximateReceiveCount"],
        )
        for message in response.get("Messages", []):
            try:
                handle(message)
                sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=message["ReceiptHandle"])
            except BadFile as e:
                # Permanent: the file is wrong, so retrying can't help. Fail the job now.
                log.warning("job failed, bad file: %s", e)
                if mark_failed(message, str(e)):
                    sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=message["ReceiptHandle"])
                # If the database couldn't be updated, keep the message so it is tried again.
            except Exception as e:
                # Temporary (database down, network error): let SQS retry it.
                attempts = int(message["Attributes"]["ApproximateReceiveCount"])
                log.exception("job failed (attempt %s of %s)", attempts, MAX_ATTEMPTS)
                if attempts >= MAX_ATTEMPTS:
                    mark_failed(message, str(e))
                # The message is not deleted. SQS shows it again after the visibility timeout,
                # and after MAX_ATTEMPTS tries it moves to the dead-letter queue.
    log.info("worker stopped")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--check":
        # Local test without AWS: python worker.py --check samples/invoices.csv
        with open(sys.argv[2], encoding="utf-8") as f:
            v, i, fl, t = process_csv(f.read())
        print(json.dumps(summarize(v, i, fl, t), indent=2))
        print(build_report(v, i, fl))
    else:
        main()
