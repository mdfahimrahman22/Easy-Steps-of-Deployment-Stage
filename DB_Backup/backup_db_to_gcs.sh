#!/bin/bash

# --- Database Backup to Google Cloud Storage (GCS) ---
# Supports both Django (.env / .env.prod) and Next.js/Node.js (DATABASE_URL / NODE_ENV) projects.
# Reads all credentials from .env / .env.db_backup. Do NOT hardcode secrets here.

set -o pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" >/dev/null 2>&1 && pwd )"

# 1. Load variables from .env files safely (handles CRLF and special characters)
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

        # Strip surrounding single or double quotes
        value="${value%\"}"
        value="${value#\"}"
        value="${value%\'}"
        value="${value#\'}"
        value="${value//$'\r'/}"

        export "$key"="$value"
    done < "$env_file"
}

# Pre-load .env.db_backup if present so DB_BACKUP_ENV can auto-select .env.prod / .env.dev
if [ -f "$DIR/.env.db_backup" ]; then
    load_env_file "$DIR/.env.db_backup"
fi

# Resolve target env file: ENV_FILE > $1 (dev|prod) > .env > .env.prod > .env.dev > DB_BACKUP_ENV
TARGET_ENV="${ENV_FILE:-}"
if [ -z "$TARGET_ENV" ]; then
    if [ "$1" = "dev" ] || [ "$1" = "prod" ]; then
        TARGET_ENV="$DIR/.env.$1"
    elif [ -f "$DIR/.env" ]; then
        TARGET_ENV="$DIR/.env"
    elif [ -f "$DIR/.env.prod" ] && [ ! -f "$DIR/.env.dev" ]; then
        TARGET_ENV="$DIR/.env.prod"
    elif [ -f "$DIR/.env.dev" ] && [ ! -f "$DIR/.env.prod" ]; then
        TARGET_ENV="$DIR/.env.dev"
    elif [ -n "${DB_BACKUP_ENV:-}" ] && [ -f "$DIR/.env.${DB_BACKUP_ENV}" ]; then
        TARGET_ENV="$DIR/.env.${DB_BACKUP_ENV}"
    elif [ -f "$DIR/.env.prod" ] && [ -f "$DIR/.env.dev" ]; then
        echo "Error: Both .env.dev and .env.prod exist and no .env found. Run: $0 prod (or dev)"
        exit 1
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

# Re-load .env.db_backup so backup-specific overrides always win
if [ -f "$DIR/.env.db_backup" ]; then
    load_env_file "$DIR/.env.db_backup"
fi

# 2. Parse DATABASE_URL if individual DB_NAME/DB_HOST variables are not set (common in Next.js/Prisma)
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
KEEP_LOCAL="${DB_BACKUP_KEEP_LOCAL:-0}"

# Resolve environment folder on GCS (prod vs dev)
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

# 3. Validate required variables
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
if ! command -v gcloud >/dev/null 2>&1; then
    echo "Error: gcloud CLI is not installed or not in PATH."
    exit 1
fi

# Authenticate with service account JSON key if provided; otherwise rely on VM attached service account
if [ -n "$GCS_KEY_FILE" ]; then
    if [ ! -f "$GCS_KEY_FILE" ]; then
        echo "Error: GCS key file not found at $GCS_KEY_FILE"
        exit 1
    fi
    export CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE="$GCS_KEY_FILE"
fi

# Local setup
DATE=$(date +%Y%m%d_%H%M%S)
BACKUP_DIR="$DIR/db_backups"
FILE_NAME="db_backup_${DATE}.dump"
FILE_PATH="${BACKUP_DIR}/${FILE_NAME}"

mkdir -p "$BACKUP_DIR"

echo "--------------------------------------------------"
echo "SQL Backup Started at: $(date)"
echo "Target DB : $DB_NAME on $DB_HOST:$DB_PORT (User: $DB_USER)"
echo "GCS Dest  : gs://$GCS_BUCKET/$GCS_PREFIX/$FILE_NAME"
echo "--------------------------------------------------"

# 4. Perform pg_dump
export PGPASSWORD="$DB_PASS"
echo "Dumping database: $DB_NAME..."

PG_DUMP_BIN="pg_dump"
DB_VERSION=$(psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -tAc "SHOW server_version_num;" 2>/dev/null | cut -c 1-2)

if [ -n "$DB_VERSION" ] && [[ "$DB_VERSION" =~ ^[0-9]+$ ]]; then
    VERSION_SPECIFIC_DUMP="/usr/lib/postgresql/${DB_VERSION}/bin/pg_dump"
    if [ -x "$VERSION_SPECIFIC_DUMP" ]; then
        PG_DUMP_BIN="$VERSION_SPECIFIC_DUMP"
        echo "Detected PostgreSQL Server Version: ${DB_VERSION}. Using matching client: $PG_DUMP_BIN"
    fi
fi

$PG_DUMP_BIN \
    -h "$DB_HOST" \
    -p "$DB_PORT" \
    -U "$DB_USER" \
    -d "$DB_NAME" \
    -F c \
    --no-owner \
    --no-privileges \
    -f "$FILE_PATH"

DUMP_EXIT=$?
unset PGPASSWORD

if [ $DUMP_EXIT -ne 0 ]; then
    echo "Error: Database backup failed (pg_dump exit code: $DUMP_EXIT)!"
    rm -f "$FILE_PATH"
    exit 1
fi

echo "Backup local file created: $FILE_PATH ($(du -h "$FILE_PATH" | cut -f1))"

# Verify the dump contains schema (DDL), not just data
SCHEMA_COUNT=$(pg_restore -l "$FILE_PATH" 2>/dev/null | grep -c '^[0-9].*TABLE ' || true)
if [ "$SCHEMA_COUNT" -eq 0 ]; then
    echo "WARNING: Dump appears to contain NO schema (TABLE definitions)!"
    echo "Aborting upload to prevent an incomplete backup from reaching GCS."
    rm -f "$FILE_PATH"
    exit 1
fi
echo "Schema check passed: $SCHEMA_COUNT table(s) found in dump."

# 5. Upload to GCS
GCS_URI="gs://$GCS_BUCKET/$GCS_PREFIX/$FILE_NAME"
echo "Uploading to GCS ($GCS_URI)..."

gcloud storage cp "$FILE_PATH" "$GCS_URI"
UPLOAD_EXIT=$?

if [ $UPLOAD_EXIT -eq 0 ]; then
    echo "Upload successful: $GCS_URI"
    if [ "$KEEP_LOCAL" != "1" ]; then
        rm -f "$FILE_PATH"
        echo "Local file removed to save disk space."
    fi
else
    echo "Error: GCS upload failed (exit code: $UPLOAD_EXIT)!"
    exit 1
fi

echo "--------------------------------------------------"
echo "Backup Completed Successfully at: $(date)"
echo "--------------------------------------------------"
