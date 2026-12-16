USE ROLE SYSADMIN;

CREATE TABLE IF NOT EXISTS NYC_TAXI_DB.RAW.RAW_TAXI_TRIPS (
    VendorID INT,
    tpep_pickup_datetime VARIANT,
    tpep_dropoff_datetime VARIANT,
    passenger_count INT,
    trip_distance FLOAT,
    RatecodeID INT,
    store_and_fwd_flag STRING,
    PULocationID INT,
    DOLocationID INT,
    payment_type INT,
    fare_amount FLOAT,
    extra FLOAT,
    mta_tax FLOAT,
    tip_amount FLOAT,
    tolls_amount FLOAT,
    improvement_surcharge FLOAT,
    total_amount FLOAT,
    congestion_surcharge FLOAT,
    Airport_fee FLOAT,
    cbd_congestion_fee FLOAT,
    source_filename VARCHAR NOT NULL,
    loaded_at TIMESTAMP_LTZ NOT NULL
);

CREATE TABLE IF NOT EXISTS NYC_TAXI_DB.RAW.RAW_TAXI_ZONES (
    LocationID INT NOT NULL,
    Borough VARCHAR NOT NULL,
    Zone VARCHAR NOT NULL,
    service_zone VARCHAR,
    source_filename VARCHAR NOT NULL,
    loaded_at TIMESTAMP_LTZ NOT NULL
);
