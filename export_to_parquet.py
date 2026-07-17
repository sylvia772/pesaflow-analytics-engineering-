# =============================================================================
# export_to_parquet.py
# Purpose: Export Gold layer tables to parquet and JSON formats
#          Parquet → ML team for model training
#          JSON → alternative format for other consumers
# Error handling: Each export is wrapped in try/except so one failure
#                 doesn't silently kill the rest. All errors are logged
#                 and a summary is printed at the end.
# =============================================================================

import os
import logging
import pandas as pd
from google.cloud import bigquery
from google.oauth2 import service_account
from dotenv import load_dotenv

load_dotenv()

# =============================================================================
# LOGGING SETUP
# Logs to both console (so you see it) and a file (so you can review later)
# =============================================================================
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s — %(levelname)s — %(message)s',
    handlers=[
        logging.StreamHandler(),                        # prints to terminal
        logging.FileHandler('export_log.txt', mode='w') # saves to file
    ]
)
logger = logging.getLogger(__name__)

PROJECT_ID          = os.getenv("GCP_PROJECT_ID")
SERVICE_ACCOUNT_FILE = os.getenv("GCP_SERVICE_ACCOUNT")

# =============================================================================
# BIGQUERY CONNECTION
# =============================================================================
try:
    credentials = service_account.Credentials.from_service_account_file(
        SERVICE_ACCOUNT_FILE
    )
    client = bigquery.Client(
        project=PROJECT_ID,
        credentials=credentials
    )
    logger.info("✓ BigQuery connection established")
except Exception as e:
    logger.error(f"✗ Failed to connect to BigQuery: {e}")
    raise

# =============================================================================
# DATE CONVERSION FOR JSON
# Converts date columns to strings for JSON compatibility
# Logs a warning if a column fails to convert instead of crashing
# =============================================================================
def convert_dates_to_string(df):
    for col in df.columns:
        if str(df[col].dtype) in ['dbdate', 'object']:
            try:
                df[col] = df[col].astype(str)
            except Exception as e:
                # log the warning but don't crash — skip that column
                logger.warning(f"  ⚠ Could not convert column '{col}' to string: {e}")
    return df

# =============================================================================
# EXPORT TABLES
# =============================================================================
tables = [
    'fact_loans',
    'mart_customer_profile',
    'mart_cohort_analysis',
    'mart_rfm_segments',
    'mart_collection_perf'
]

# track successes and failures for summary at end
successful_exports = []
failed_exports = []

for table in tables:
    logger.info(f"Starting export: {table}")

    # --- fetch from BigQuery ---
    try:
        df = client.query(f"""
            SELECT * FROM `{PROJECT_ID}.mart_pesaflow.{table}`
        """).to_dataframe()
        logger.info(f"  ✓ Fetched {len(df)} rows from BigQuery")
    except Exception as e:
        logger.error(f"  ✗ Failed to fetch {table} from BigQuery: {e}")
        failed_exports.append(f"{table} (BigQuery fetch)")
        continue  # skip to next table, don't try to export

    # --- export to parquet ---
    try:
        df.to_parquet(f"{table}.parquet", index=False)
        logger.info(f"  ✓ {table}.parquet exported successfully")
        successful_exports.append(f"{table}.parquet")
    except Exception as e:
        logger.error(f"  ✗ Failed to export {table}.parquet: {e}")
        failed_exports.append(f"{table}.parquet")

    # --- export to json ---
    try:
        df_json = convert_dates_to_string(df.copy())
        df_json.to_json(f"{table}.json", orient="records", indent=2)
        logger.info(f"  ✓ {table}.json exported successfully")
        successful_exports.append(f"{table}.json")
    except Exception as e:
        logger.error(f"  ✗ Failed to export {table}.json: {e}")
        failed_exports.append(f"{table}.json")

# =============================================================================
# EXPORT SUMMARY
# Always prints at the end so you know exactly what succeeded and what failed
# =============================================================================
logger.info("=" * 60)
logger.info(f"EXPORT SUMMARY")
logger.info(f"Successful: {len(successful_exports)}")
for s in successful_exports:
    logger.info(f"  ✓ {s}")

if failed_exports:
    logger.error(f"Failed: {len(failed_exports)}")
    for f in failed_exports:
        logger.error(f"  ✗ {f}")
else:
    logger.info("All exports completed successfully — no failures!")
logger.info("=" * 60)