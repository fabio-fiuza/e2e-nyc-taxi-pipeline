USE ROLE SYSADMIN;
USE WAREHOUSE NYC_TAXI_WH;

-- Load monthly Yellow Taxi Parquets from every year/month partition in the stage.
COPY INTO NYC_TAXI_DB.RAW.RAW_TAXI_TRIPS
    FROM @NYC_TAXI_DB.RAW.NYC_TAXI_YELLOW_STAGE
    PATTERN = '(^|.*/)year=[0-9]{4}/month=(0[1-9]|1[0-2])/yellow_tripdata-[0-9]{4}-(0[1-9]|1[0-2])[.]parquet$'
    MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
    INCLUDE_METADATA = (
        source_filename = METADATA$FILENAME,
        loaded_at = METADATA$START_SCAN_TIME
    )
    ON_ERROR = ABORT_STATEMENT;
