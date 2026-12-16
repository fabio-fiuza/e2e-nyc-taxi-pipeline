import argparse
import csv
import math
import os
import sys
from datetime import date
from pathlib import Path
from tempfile import TemporaryDirectory
from time import sleep
from typing import Any

import boto3
import requests
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError
from dotenv import load_dotenv
from loguru import logger

RETRYABLE_HTTP_STATUSES = {429, 500, 502, 503, 504}
DOWNLOAD_ATTEMPTS = 4


def parse_args() -> argparse.Namespace:
    """Parse command-line arguments for the NYC Yellow Taxi data ingestion script.

    Args:
        None

    Returns:
        argparse.Namespace: Parsed command-line arguments.
    """
    parser = argparse.ArgumentParser(
        description="Ingest NYC taxi zones and monthly Yellow Taxi trips into the S3 landing zone."
    )

    parser.add_argument(
        "-y",
        "--year",
        type=int,
        help="Year of the data to ingest",
    )
    parser.add_argument(
        "-m",
        "--month",
        type=int,
        help="Month of the data to ingest",
    )
    parser.add_argument(
        "-b",
        "--bucket",
        default=os.getenv("S3_BUCKET_NAME"),
        help="S3 bucket name (default: from .env)",
    )
    parser.add_argument(
        "-p",
        "--prefix",
        default=os.getenv("S3_LANDING_PREFIX"),
        help="S3 prefix for monthly trips (default: from .env)",
    )
    parser.add_argument(
        "--connect-timeout",
        type=float,
        default=10.0,
        help="Connection timeout in seconds (default: 10.0)",
    )
    parser.add_argument(
        "--read-timeout",
        type=float,
        default=60.0,
        help="Read timeout in seconds (default: 60.0)",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Overwrite all selected objects in S3",
    )

    parser.add_argument(
        "--zones-only", action="store_true", help="Ingest only the zone lookup CSV"
    )
    args = parser.parse_args()

    if args.zones_only:
        if args.year is not None or args.month is not None:
            parser.error("--zones-only cannot be combined with --year or --month")
    elif args.year is None or args.month is None:
        parser.error("Please provide --year and --month or use --zones-only")
    else:
        try:
            date(args.year, args.month, 1)
        except (ValueError, OverflowError):
            parser.error("Please provide a valid year and month")

    if not args.bucket or not args.bucket.strip():
        parser.error("Please provide --bucket or set S3_BUCKET_NAME in .env")

    for timeout in (args.connect_timeout, args.read_timeout):
        if not math.isfinite(timeout) or timeout <= 0:
            parser.error("Timeouts must be positive finite numbers in seconds")

    return args


def download_file(
    url: str,
    destination: Path,
    timeout: tuple[float, float],
) -> bool:
    """Download a file from the given URL to the specified destination path.

    Args:
        url (str): The URL of the file to download.
        destination (Path): The local path where the file will be saved.
        timeout (tuple[float, float]): A tuple containing the connection and read timeouts in seconds.

    Returns:
        bool: True if the download was successful, False if the file was not found (404).
    """
    for attempt in range(1, DOWNLOAD_ATTEMPTS + 1):
        try:
            with requests.get(url, stream=True, timeout=timeout) as response:
                if response.status_code == 404 and destination.suffix == ".parquet":
                    logger.warning(
                        "Monthly file not yet available from TLC (404): {}", url
                    )
                    return False

                response.raise_for_status()

                with destination.open("wb") as output:
                    for chunk in response.iter_content(chunk_size=1024 * 1024):
                        output.write(chunk)

            return True

        except requests.HTTPError as error:
            if error.response.status_code not in RETRYABLE_HTTP_STATUSES:
                raise

            if attempt == DOWNLOAD_ATTEMPTS:
                raise

            reason = f"HTTP {error.response.status_code}"

        except (
            requests.ConnectionError,
            requests.Timeout,
            requests.exceptions.ChunkedEncodingError,
        ) as error:
            if attempt == DOWNLOAD_ATTEMPTS:
                raise

            reason = type(error).__name__

        delay = 2 ** (attempt - 1)

        logger.warning(f"Download failed ({reason}). New attempt in {delay} s.")

        sleep(delay)

    raise RuntimeError("Trying to download the file failed after multiple attempts.")


def trip_source_and_key(args: argparse.Namespace) -> tuple[str, str]:
    dataset = os.getenv("YELLOW_TRIPS_DATASET_NAME", "").strip("/")
    base_url = os.getenv("NYC_TAXI_TRIPS_BASE_URL", "").rstrip("/")

    if not dataset:
        raise ValueError("Please define YELLOW_TRIPS_DATASET_NAME in the .env file")

    if not base_url:
        raise ValueError("Please define NYC_TAXI_TRIPS_BASE_URL in the .env file")

    month = f"{args.year:04d}-{args.month:02d}"
    filename = f"{dataset}-{month}.parquet"
    partition = f"year={args.year:04d}/month={args.month:02d}"

    prefix = (args.prefix or "").strip("/")
    key = "/".join(part for part in (prefix, partition, filename) if part)

    url = f"{base_url}/{dataset}_{month}.parquet"
    return url, key


def object_exists(s3: Any, bucket: str, key: str) -> bool:
    try:
        s3.head_object(Bucket=bucket, Key=key)
        return True
    except ClientError as error:
        code = error.response["Error"]["Code"]
        if code in {"404", "NoSuchKey", "NotFound"}:
            return False
        if code not in {"403", "AccessDenied"}:
            raise
        # Existing ingestion profiles may only have ListBucket and PutObject.
        result = s3.list_objects_v2(Bucket=bucket, Prefix=key, MaxKeys=1)
        return any(item["Key"] == key for item in result.get("Contents", []))


def validate_file(path: Path) -> None:
    if path.suffix == ".csv":
        with path.open(encoding="utf-8-sig", newline="") as source:
            rows = csv.reader(source, strict=True)
            if next(rows, None) != ["LocationID", "Borough", "Zone", "service_zone"]:
                raise ValueError("Unexpected TLC zone lookup header")
            count = 0
            for row in rows:
                if len(row) != 4 or not row[0].isdigit():
                    raise ValueError("Invalid TLC zone lookup row")
                count += 1
            if not count:
                raise ValueError("Empty TLC zone lookup")
        return

    with path.open("rb") as body:
        if path.stat().st_size < 12 or body.read(4) != b"PAR1":
            raise ValueError("The TLC response does not contain a valid Parquet file.")

        body.seek(-4, os.SEEK_END)
        if body.read(4) != b"PAR1":
            raise ValueError("The downloaded Parquet file is incomplete.")


def ingest_file(args: argparse.Namespace, s3: Any, url: str, key: str) -> None:
    filename = Path(key).name
    target = f"s3://{args.bucket}/{key}"
    timeout = (args.connect_timeout, args.read_timeout)

    if not args.force and object_exists(s3, args.bucket, key):
        logger.info(f"Object already exists in S3. Ingestion skipped: {target}")
        return

    with TemporaryDirectory(prefix="nyc-taxi-") as temp_dir:
        destination = Path(temp_dir) / filename
        logger.info(f"Downloading {url}")

        if not download_file(url, destination, timeout):
            return

        validate_file(destination)
        size = destination.stat().st_size

        with destination.open("rb") as body:
            condition = {} if args.force else {"IfNoneMatch": "*"}

            try:
                s3.put_object(
                    Bucket=args.bucket,
                    Key=key,
                    Body=body,
                    ContentLength=size,
                    ContentType="text/csv"
                    if destination.suffix == ".csv"
                    else "application/octet-stream",
                    **condition,
                )
            except ClientError as error:
                if not args.force and error.response["Error"]["Code"] in {
                    "412",
                    "PreconditionFailed",
                }:
                    logger.info(
                        f"Object already exists in S3. Ingestion skipped: {target}"
                    )
                    return
                raise

    size_mb = size / (1024**2)
    logger.info(f"Upload completed: {target} ({size_mb:.2f} MB)")


def ingest(args: argparse.Namespace) -> None:
    trips = None if args.zones_only else trip_source_and_key(args)
    zones_url = (
        os.getenv("NYC_TAXI_ZONES_URL")
        or "https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv"
    )
    zones_prefix = (os.getenv("S3_ZONES_PREFIX") or "landing/zones").strip("/")
    config = Config(
        connect_timeout=args.connect_timeout,
        read_timeout=args.read_timeout,
        retries={"mode": "standard", "total_max_attempts": 4},
    )

    s3 = boto3.client("s3", config=config)

    ingest_file(args, s3, zones_url, f"{zones_prefix}/taxi_zone_lookup.csv")
    if trips:
        ingest_file(args, s3, *trips)


def main() -> int:

    load_dotenv(Path(__file__).resolve().parents[1] / ".env", override=False)
    args = parse_args()
    logger.remove()
    logger.add(sys.stderr, format="{time:YYYY-MM-DD HH:mm:ss Z} | {level} | {message}")

    try:
        ingest(args)

    except (
        csv.Error,
        BotoCoreError,
        ClientError,
        requests.RequestException,
        OSError,
        ValueError,
    ) as error:
        logger.error(f"Ingestion failed: {error}")

        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
