# =============================================================================
# extract_to_bigquery.py
# Purpose: Extract all tables from PostgreSQL (Pesaflow operational database)
#          and load into BigQuery raw_pesaflow dataset (Bronze layer)
#
# This is the E and L in ELT:
#   E → Extract from PostgreSQL using SQLAlchemy
#   L → Load into BigQuery using google-cloud-bigquery
#   T → Transform happens later inside BigQuery using dbt
#
# Design decisions:
#   - Environment variables for all credentials (never hardcode passwords)
#   - WRITE_TRUNCATE for idempotency (safe to run multiple times)
#   - astype(str) preserves raw data exactly as Bronze layer principle
#   - Each table becomes one BigQuery table in raw_pesaflow dataset
# =============================================================================

import os
import pandas as pd
from sqlalchemy import create_engine
from google.cloud import bigquery
from google.oauth2 import service_account
from dotenv import load_dotenv

# =============================================================================
# LOAD ENVIRONMENT VARIABLES
# Reads from .env file — keeps credentials out of code
# =============================================================================
load_dotenv()

# PostgreSQL connection settings
PG_HOST     = os.getenv("PG_HOST")
PG_PORT     = os.getenv("PG_PORT")
PG_DATABASE = os.getenv("PG_DATABASE")
PG_USER     = os.getenv("PG_USER")
PG_PASSWORD = os.getenv("PG_PASSWORD")

# BigQuery settings
GCP_PROJECT_ID      = os.getenv("GCP_PROJECT_ID")
GCP_SERVICE_ACCOUNT = os.getenv("GCP_SERVICE_ACCOUNT")
BQ_DATASET          = os.getenv("BQ_DATASET")

# =============================================================================
# TABLES TO EXTRACT
# List of all PostgreSQL tables to pull from PesaFlow database
# Add or remove tables here as the source schema evolves
# =============================================================================
TABLES = [
    'customers',
    'loan_applications',
    'loans',
    'repayments',
    'collection_events',
    'credit_scores'
]

# =============================================================================
# POSTGRESQL CONNECTION
# SQLAlchemy creates a connection engine to PostgreSQL
# Connection string format: postgresql://user:password@host:port/database
# =============================================================================
print("Connecting to PostgreSQL...")
pg_connection_string = (
    f"postgresql://{PG_USER}:{PG_PASSWORD}@{PG_HOST}:{PG_PORT}/{PG_DATABASE}"
)
engine = create_engine(pg_connection_string)
print("✓ PostgreSQL connection established")

# =============================================================================
# BIGQUERY CONNECTION
# Service account JSON authenticates with Google Cloud
# =============================================================================
print("Connecting to BigQuery...")
credentials = service_account.Credentials.from_service_account_file(
    GCP_SERVICE_ACCOUNT
)
bq_client = bigquery.Client(
    project=GCP_PROJECT_ID,
    credentials=credentials
)
print("✓ BigQuery connection established")

# =============================================================================
# COLUMN NAME CLEANING
# BigQuery does not allow special characters in column names
# This standardises all column names before loading
# =============================================================================
def clean_column_names(df):
    df.columns = (
        df.columns
        .str.strip()
        .str.lower()
        .str.replace(" ", "_", regex=False)
        .str.replace("/", "_", regex=False)
        .str.replace("(", "", regex=False)
        .str.replace(")", "", regex=False)
        .str.replace(">", "gt", regex=False)
        .str.replace("<", "lt", regex=False)
        .str.replace(".", "", regex=False)
        .str.replace("'", "", regex=False)
    )
    # Only drop completely empty column headers
    # Never drop columns with actual data — that happens in Silver
    df = df.loc[:, df.columns.str.strip() != ""]
    return df

# =============================================================================
# EXTRACT AND LOAD
# For each table:
#   1. Read from PostgreSQL into pandas dataframe
#   2. Convert all values to string (Bronze = raw, no type assumptions)
#   3. Clean column names for BigQuery compatibility
#   4. Load into BigQuery with WRITE_TRUNCATE (idempotent)
# =============================================================================
print(f"\nStarting extraction from PostgreSQL → BigQuery ({BQ_DATASET})...")
print("=" * 60)

for table in TABLES:
    print(f"\nExtracting: {table}")

    # Read full table from PostgreSQL
    df = pd.read_sql_query(f"SELECT * FROM {table}", engine)
    print(f"  → {len(df)} rows extracted from PostgreSQL")

    # Convert everything to string — Bronze layer keeps data raw
    # Type casting and cleaning happens in Silver (dbt)
    df = df.astype(str)

    # Clean column names for BigQuery compatibility
    df = clean_column_names(df)

    # Full BigQuery table address: project.dataset.table
    table_id = f"{GCP_PROJECT_ID}.{BQ_DATASET}.{table}"

    # Configure load job
    job_config = bigquery.LoadJobConfig(
        # WRITE_TRUNCATE = delete and replace on every run
        # This ensures idempotency — running twice gives same result
        write_disposition="WRITE_TRUNCATE"
    )

    # Load into BigQuery
    job = bq_client.load_table_from_dataframe(
        df, table_id, job_config=job_config
    )
    job.result()

    print(f"  ✓ Loaded into {table_id}")

print("\n" + "=" * 60)
print("All tables loaded successfully into raw_pesaflow!")
print("Bronze layer complete. Ready for dbt transformations.")