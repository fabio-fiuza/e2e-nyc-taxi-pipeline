USE ROLE SYSADMIN;
USE WAREHOUSE NYC_TAXI_WH;

-- Load a complete snapshot before replacing the previous lookup.
CREATE OR REPLACE TEMPORARY TABLE NYC_TAXI_DB.RAW.TMP_TAXI_ZONES
    LIKE NYC_TAXI_DB.RAW.RAW_TAXI_ZONES;

COPY INTO NYC_TAXI_DB.RAW.TMP_TAXI_ZONES
    FROM @NYC_TAXI_DB.RAW.NYC_TAXI_ZONES_STAGE
    FILES = ('taxi_zone_lookup.csv')
    MATCH_BY_COLUMN_NAME = CASE_INSENSITIVE
    INCLUDE_METADATA = (
        source_filename = METADATA$FILENAME,
        loaded_at = METADATA$START_SCAN_TIME
    )
    ON_ERROR = ABORT_STATEMENT;

EXECUTE IMMEDIATE $$
DECLARE
    invalid_lookup EXCEPTION (-20001, 'Expected unique TLC LocationIDs 1 through 265.');
    valid_lookup BOOLEAN;
BEGIN
    SELECT COUNT(*) = 265 AND COUNT(DISTINCT LocationID) = 265
        AND MIN(LocationID) = 1 AND MAX(LocationID) = 265
    INTO :valid_lookup
    FROM NYC_TAXI_DB.RAW.TMP_TAXI_ZONES;

    IF (NOT valid_lookup) THEN
        RAISE invalid_lookup;
    END IF;

    INSERT OVERWRITE INTO NYC_TAXI_DB.RAW.RAW_TAXI_ZONES
        (LocationID, Borough, Zone, service_zone, source_filename, loaded_at)
    SELECT LocationID, Borough, Zone, service_zone, source_filename, loaded_at
    FROM NYC_TAXI_DB.RAW.TMP_TAXI_ZONES;
    RETURN SQLROWCOUNT;
END;
$$;

SELECT source_filename, loaded_at, COUNT(*) AS zone_count,
    COUNT(DISTINCT LocationID) AS distinct_ids
FROM NYC_TAXI_DB.RAW.RAW_TAXI_ZONES
GROUP BY source_filename, loaded_at;
