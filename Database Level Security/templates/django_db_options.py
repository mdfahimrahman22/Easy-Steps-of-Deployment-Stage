"""PostgreSQL connection options."""


def build_database_options(use_pgbouncer, sslmode="", sslrootcert=""):
    """
    Return libpq options for the default database.

    TLS options apply only to direct connections: behind PgBouncer the application talks to
    the pooler inside the Docker network and the pooler verifies the server.
    """
    options = {
        "keepalives": 1,
        "keepalives_idle": 30,
        "keepalives_interval": 10,
        "keepalives_count": 5,
    }
    if not use_pgbouncer:
        if sslmode:
            options["sslmode"] = sslmode
        if sslrootcert:
            options["sslrootcert"] = sslrootcert
    return options
