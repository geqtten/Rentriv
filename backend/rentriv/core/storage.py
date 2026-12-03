import os
from functools import lru_cache


@lru_cache
def s3():
    import boto3
    from botocore.config import Config

    return boto3.client(
        "s3", endpoint_url=os.environ.get("S3_ENDPOINT"),
        config=Config(connect_timeout=5, read_timeout=15, retries={"max_attempts": 2}),
    )


def put(db, key, content, mime):
    bucket = os.environ.get("S3_BUCKET")
    if bucket:
        s3().put_object(Bucket=bucket, Key=key, Body=content, ContentType=mime)
    else:
        db.execute("INSERT INTO blobs VALUES (%s,%s) ON CONFLICT DO NOTHING", (key, content))


def get(db, key):
    bucket = os.environ.get("S3_BUCKET")
    if bucket:
        with s3().get_object(Bucket=bucket, Key=key)["Body"] as body:
            return body.read()
    return db.execute("SELECT content FROM blobs WHERE object_key=%s", (key,)).fetchone()["content"]
