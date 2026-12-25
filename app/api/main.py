"""invoiceflow API: creates jobs and hands out upload and download links."""
import json
import os
import uuid
from contextlib import asynccontextmanager

import boto3
from botocore.config import Config
import psycopg
from fastapi import FastAPI, HTTPException

REGION = os.environ.get("AWS_REGION", "eu-central-1")
BUCKET = os.environ.get("BUCKET_NAME", "")
DB_HOST = os.environ.get("DB_HOST", "")
DB_NAME = os.environ.get("DB_NAME", "invoiceflow")
DB_SECRET_ARN = os.environ.get("DB_SECRET_ARN", "")
LINK_SECONDS = 600

# Sign URLs with the regional endpoint (bucket.s3.<region>.amazonaws.com).
# The global endpoint answers 307 for new buckets outside us-east-1 for a while,
# and the redirect breaks the signature, so uploads would fail.
s3 = boto3.client(
    "s3",
    region_name=REGION,
    endpoint_url=f"https://s3.{REGION}.amazonaws.com",
    config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}),
)
secrets = boto3.client("secretsmanager", region_name=REGION)

SCHEMA = """
CREATE TABLE IF NOT EXISTS jobs (
    id          UUID PRIMARY KEY,
    status      TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    finished_at TIMESTAMPTZ,
    summary     JSONB,
    error       TEXT
)
"""


def db():
    """Open a database connection. The password is read from Secrets Manager every time,
    so a rotated password is picked up without restarting the container."""
    secret = json.loads(secrets.get_secret_value(
        SecretId=DB_SECRET_ARN)["SecretString"])
    return psycopg.connect(
        host=DB_HOST,
        dbname=DB_NAME,
        user=secret["username"],
        password=secret["password"],
        sslmode="require",
        connect_timeout=5,
    )


@asynccontextmanager
async def lifespan(app):
    if DB_HOST:  # skipped when running locally without a database
        with db() as conn:
            conn.execute(SCHEMA)
    yield


app = FastAPI(title="invoiceflow-api v2", lifespan=lifespan)


@app.get("/health")
def health():
    """Used by the load balancer. It doesn't touch the database on purpose,
    so a database problem doesn't make every container look broken."""
    return {"status": "ok"}


@app.post("/jobs", status_code=201)
def create_job():
    job_id = str(uuid.uuid4())
    with db() as conn:
        conn.execute(
            "INSERT INTO jobs (id, status) VALUES (%s::uuid, 'PENDING')", (job_id,))
    upload_url = s3.generate_presigned_url(
        "put_object",
        Params={"Bucket": BUCKET, "Key": f"uploads/{job_id}.csv"},
        ExpiresIn=LINK_SECONDS,
    )
    return {"job_id": job_id, "upload_url": upload_url, "expires_in": LINK_SECONDS}


@app.get("/jobs/{job_id}")
def get_job(job_id: uuid.UUID):
    with db() as conn:
        row = conn.execute(
            "SELECT status, summary, error, created_at, finished_at FROM jobs WHERE id = %s::uuid",
            (str(job_id),),
        ).fetchone()
    if row is None:
        raise HTTPException(status_code=404, detail="job not found")

    status, summary, error, created_at, finished_at = row
    result = {
        "job_id": str(job_id),
        "status": status,
        "summary": summary,
        "error": error,
        "created_at": created_at,
        "finished_at": finished_at,
    }
    if status == "DONE":
        result["report_url"] = s3.generate_presigned_url(
            "get_object",
            Params={"Bucket": BUCKET, "Key": f"reports/{job_id}.csv"},
            ExpiresIn=LINK_SECONDS,
        )
    return result
