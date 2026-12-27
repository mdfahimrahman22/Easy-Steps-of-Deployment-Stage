#!/bin/bash

# --- Restore Database from Google Cloud Storage (GCS) Backup ---
# Supports both Django (.env / .env.prod) and Next.js/Node.js (DATABASE_URL) projects.
# Reads all credentials from .env / .env.db_backup. Do NOT hardcode secrets here.
#
# USAGE:
#   ./restore_db_from_gcs.sh                          # Auto: downloads latest backup from GCS
#   ./restore_db_from_gcs.sh <backup_filename>         # Downloads specific file from GCS
#   ./restore_db_from_gcs.sh <absolute_local_path>     # Uses a local file directly (no GCS download)

set -o pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

load_env_file() {
    local env_file="$1"
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        line="${line//$'\r'/}"

        [[ "$line" =~ ^#.*$ ]] && continue
        [[ "$line" =~ ^[[:space:]]*$ ]] && continue

        local key="${line%%=*}"
        local value="${line#*=}"

        key=$(echo "$key" | tr -d '\r' | xargs)
        value="${value//$'\r'/}"

        value="${value%\"}"
        value="${value#\"}"
        value="${value%\'}"
        value="${value#\'}"
        value="${value//$'\r'/}"

        export "$key"="$value"
    done < "$env_file"
}

if [ -f "$DIR/.env.db_backup" ]; then
    load_env_file "$DIR/.env.db_backup"
fi

TARGET_ENV="${ENV_FILE:-}"
if [ -z "$TARGET_ENV" ]; then
    if [ -f "$DIR/.env" ]; then
        TARGET_ENV="$DIR/.env"
    elif [ -f "$DIR/.env.prod" ] && [ ! -f "$DIR/.env.dev" ]; then
        TARGET_ENV="$DIR/.env.prod"
    elif [ -f "$DIR/.env.dev" ] && [ ! -f "$DIR/.env.prod" ]; then
        TARGET_ENV="$DIR/.env.dev"
    elif [ -n "${DB_BACKUP_ENV:-}" ] && [ -f "$DIR/.env.${DB_BACKUP_ENV}" ]; then
        TARGET_ENV="$DIR/.env.${DB_BACKUP_ENV}"
    fi
elif [[ "$TARGET_ENV" != /* ]]; then
    TARGET_ENV="$DIR/$TARGET_ENV"
fi

if [ -n "$TARGET_ENV" ] && [ -f "$TARGET_ENV" ]; then
    echo "Using env file: $(basename "$TARGET_ENV")"
    load_env_file "$TARGET_ENV"
else
    echo "Error: No .env, .env.prod, or .env.dev file found in $DIR"
    exit 1
fi

if [ -f "$DIR/.env.db_backup" ]; then
    load_env_file "$DIR/.env.db_backup"
fi

# Parse DATABASE_URL if individual DB_* vars are not set
if [ -z "${DB_NAME:-}" ] && [ -n "${DATABASE_URL:-}" ]; then
    PROTO_REMOVED="${DATABASE_URL#*://}"
    USER_PASS="${PROTO_REMOVED%%@*}"
    HOST_PORT_DB="${PROTO_REMOVED#*@}"

    if [ "$USER_PASS" != "$PROTO_REMOVED" ]; then
        DB_USER="${DB_USER:-${USER_PASS%%:*}}"
        DB_PASSWORD="${DB_PASSWORD:-${USER_PASS#*:}}"
    fi

    HOST_PORT="${HOST_PORT_DB%%/*}"
    DB_WITH_PARAMS="${HOST_PORT_DB#*/}"
    DB_NAME="${DB_WITH_PARAMS%%\?*}"

    if [[ "$HOST_PORT" == *:* ]]; then
        DB_HOST="${DB_HOST:-${HOST_PORT%%:*}}"
        DB_PORT="${DB_PORT:-${HOST_PORT#*:}}"
    else
        DB_HOST="${DB_HOST:-$HOST_PORT}"
        DB_PORT="${DB_PORT:-5432}"
    fi
fi

DB_NAME=$(echo "${DB_NAME:-}" | tr -d '\r' | xargs)
DB_USER=$(echo "${DB_USER:-}" | tr -d '\r' | xargs)
DB_PASS=$(echo "${DB_PASSWORD:-}" | tr -d '\r')
DB_HOST=$(echo "${DB_HOST:-}" | tr -d '\r' | xargs)
DB_PORT=$(echo "${DB_PORT:-5432}" | tr -d '\r' | xargs)

GCS_BUCKET=$(echo "${DB_BACKUP_GCS_BUCKET:-${GCS_BACKUP_BUCKET:-}}" | tr -d '\r' | xargs)
GCS_BUCKET="${GCS_BUCKET#gs://}"
GCS_BUCKET="${GCS_BUCKET%/}"
GCS_KEY_FILE=$(echo "${DB_BACKUP_GCS_KEY_FILE:-${GOOGLE_APPLICATION_CREDENTIALS:-}}" | tr -d '\r' | xargs)

BACKUP_ENV="${DB_BACKUP_ENV:-}"
if [ -z "$BACKUP_ENV" ]; then
    if [[ "$(basename "$TARGET_ENV")" == ".env.prod" ]] \
        || [[ "${NODE_ENV,,}" == "prod"* ]] \
        || [[ "${DJANGO_ENV,,}" == "prod"* ]] \
        || [[ "${ENVIRONMENT,,}" == "prod"* ]]; then
        BACKUP_ENV="prod"
    else
        BACKUP_ENV="dev"
    fi
fi
GCS_PREFIX="${DB_BACKUP_GCS_PREFIX:-db_backups/$BACKUP_ENV}"
GCS_PREFIX="${GCS_PREFIX#/}"
GCS_PREFIX="${GCS_PREFIX%/}"

REQUIRED_VARS=("DB_NAME" "DB_USER" "DB_PASS" "DB_HOST" "DB_PORT" "GCS_BUCKET")
for var in "${REQUIRED_VARS[@]}"; do
    if [ -z "${!var}" ]; then
        echo "Error: Required variable $var is missing (check .env / .env.db_backup)"
        exit 1
    fi
done

if ! command -v gcloud >/dev/null 2>&1; then
    export PATH="/snap/bin:/usr/local/bin:$PATH"
fi

if [ -n "$GCS_KEY_FILE" ]; then
    if [ ! -f "$GCS_KEY_FILE" ]; then
        echo "Error: GCS key file not found at $GCS_KEY_FILE"
        exit 1
    fi
    export CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE="$GCS_KEY_FILE"
fi

BACKUP_DIR="$DIR/db_backups"
mkdir -p "$BACKUP_DIR"

# Resolve backup file
if [ -n "${1:-}" ] && [ -f "$1" ]; then
    FILE_PATH="$1"
    FILE_NAME=$(basename "$FILE_PATH")
    echo "Using local backup file: $FILE_PATH"
elif [ -n "${1:-}" ]; then
    FILE_NAME="$1"
    FILE_PATH="${BACKUP_DIR}/${FILE_NAME}"
    if [ -f "$FILE_PATH" ]; then
        echo "Local file already exists, skipping GCS download: $FILE_PATH"
    else
        GCS_URI="gs://$GCS_BUCKET/$GCS_PREFIX/$FILE_NAME"
        echo "Downloading from GCS: $GCS_URI ..."
        gcloud storage cp "$GCS_URI" "$FILE_PATH" || { echo "Error: Failed to download '$FILE_NAME' from GCS!"; exit 1; }
    fi
else
    echo "No backup file specified. Finding latest backup in gs://$GCS_BUCKET/$GCS_PREFIX/ ..."
    LATEST_URI=$(gcloud storage ls "gs://$GCS_BUCKET/$GCS_PREFIX/*.dump" 2>/dev/null | sort | tail -1)
    if [ -z "$LATEST_URI" ]; then
        echo "Error: No .dump files found in gs://$GCS_BUCKET/$GCS_PREFIX/"
        exit 1
    fi
    FILE_NAME=$(basename "$LATEST_URI")
    FILE_PATH="${BACKUP_DIR}/${FILE_NAME}"
    echo "Latest backup found: $FILE_NAME"

    if [ -f "$FILE_PATH" ]; then
        echo "Local file already exists, skipping GCS download: $FILE_PATH"
    else
        echo "Downloading from GCS: $LATEST_URI ..."
        gcloud storage cp "$LATEST_URI" "$FILE_PATH" || { echo "Error: Failed to download latest backup from GCS!"; exit 1; }
    fi
fi

echo "--------------------------------------------------"
echo "DB Restore Started at: $(date)"
echo "Backup file  : $FILE_NAME"
echo "File path    : $FILE_PATH"
echo "Target DB    : $DB_NAME on $DB_HOST:$DB_PORT"
echo "--------------------------------------------------"

export PGPASSWORD="$DB_PASS"
DB_EXISTS=$(psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='$DB_NAME'")
IS_NEW_DB=0

if [ "$DB_EXISTS" == "1" ]; then
    echo "Database '$DB_NAME' already exists. Restoring with --clean --if-exists."
else
    IS_NEW_DB=1
    echo "Database '$DB_NAME' does not exist. Creating it..."
    psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d postgres \
        -c "CREATE DATABASE \"$DB_NAME\" OWNER \"$DB_USER\";" || { unset PGPASSWORD; exit 1; }
    psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
        -c "GRANT CONNECT ON DATABASE \"$DB_NAME\" TO \"$DB_USER\";" \
        -c "GRANT USAGE, CREATE ON SCHEMA public TO \"$DB_USER\";" \
        -c "GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO \"$DB_USER\";" \
        -c "GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO \"$DB_USER\";"
fi

if [ "$IS_NEW_DB" -eq 0 ]; then
    pg_restore -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
        --clean --if-exists --no-owner --no-privileges -v "$FILE_PATH"
else
    pg_restore -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" \
        --no-owner --no-privileges -v "$FILE_PATH"
fi

RESTORE_EXIT=$?
unset PGPASSWORD

echo "--------------------------------------------------"
if [ $RESTORE_EXIT -eq 0 ]; then
    echo "Restore Completed Successfully at: $(date)"
else
    echo "Warning: pg_restore finished with exit code $RESTORE_EXIT (check warnings above)."
fi
echo "--------------------------------------------------"
