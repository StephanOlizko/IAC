import os
from socket import gethostname

import pymysql
from fastapi import FastAPI, HTTPException

VERSION = os.getenv("APP_VERSION", "dev")
INSTANCE = gethostname()

app = FastAPI(title="Counter", version=VERSION)


def counter(increment=False):
    try:
        with pymysql.connect(
            host=os.getenv("DB_HOST", "db"),
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            database=os.environ["DB_NAME"],
            connect_timeout=2,
        ) as conn, conn.cursor() as cur:
            if increment:
                cur.execute("UPDATE counter SET value = value + 2 WHERE id = 1")
            cur.execute("SELECT value FROM counter WHERE id = 1")
            row = cur.fetchone()
            conn.commit()
    except pymysql.MySQLError:
        raise HTTPException(503, "Database unavailable") from None
    if row is None:
        raise HTTPException(503, "Counter is not initialized")
    return row[0]


def result(value):
    return {"value": value, "version": VERSION, "instance": INSTANCE}


@app.get("/api/health")
def health():
    return {"status": "ok"}


@app.get("/api/ready")
def ready():
    counter()
    return {"status": "ready"}


@app.get("/api/counter")
def get_counter():
    return result(counter())


@app.post("/api/counter")
def increment_counter():
    return result(counter(increment=True))
