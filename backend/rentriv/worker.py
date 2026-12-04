import logging
from concurrent.futures import ThreadPoolExecutor, as_completed
from time import monotonic, sleep

from .core import storage
from .core.database import connect, initialize_database, uid
from .feature.comparison import Finding, compare, image_url
from .feature.documents import generate_pdf
from .feature.inspections import RECORD

log = logging.getLogger("rentriv.worker")


def claim(table, key):
    with connect() as db:
        db.execute(
            f"""UPDATE {table} SET state='failed' WHERE state='running' AND started_at<now()-interval '10 minutes'
                AND attempts>=3"""
        )
        return db.execute(
            f"""UPDATE {table} SET state='running',attempts=attempts+1,started_at=now()
                WHERE {key}=(SELECT {key} FROM {table}
                WHERE (state='queued' AND next_at<=now()) OR
                      (state='running' AND attempts<3 AND started_at<now()-interval '10 minutes')
                ORDER BY next_at LIMIT 1 FOR UPDATE SKIP LOCKED) RETURNING *"""
        ).fetchone()


def failed(table, key, job):
    with connect() as db:
        error = ",error='Не удалось завершить анализ. Повторите или осмотрите вручную.'" if table == "ai_jobs" else ""
        db.execute(
            f"""UPDATE {table} SET state=CASE WHEN attempts>=3 THEN 'failed' ELSE 'queued' END,
                next_at=now()+(attempts*attempts*5)*interval '1 second'{error}
                WHERE {key}=%s AND started_at=%s AND state='running'""", (job[key], job["started_at"]),
        )


def document_job():
    job = claim("documents", "inspection_id")
    if not job:
        return False
    try:
        with connect() as db:
            row = db.execute(RECORD + " WHERE i.id=%s AND i.status='confirmed'", (job["inspection_id"],)).fetchone()
            pdf = generate_pdf(db, row)
            key = f"{row['org_id']}/documents/{row['id']}"
            storage.put(db, key, pdf, "application/pdf")
            db.execute("""UPDATE documents SET object_key=%s,state='ready',generated_at=now()
                          WHERE inspection_id=%s AND started_at=%s AND state='running'""",
                       (key, row["id"], job["started_at"]))
    except Exception as exc:
        log.error("document_failed id=%s failure=%s", job["inspection_id"], type(exc).__name__)
        failed("documents", "inspection_id", job)
    return True


def compare_pair(job, pair):
    started = monotonic()
    with connect() as db:
        photos = {
            photo["id"]: photo for photo in db.execute(
                "SELECT id,object_key,sha256 FROM photos WHERE id=ANY(%s)",
                ([pair["before_id"], pair["after_id"]],),
            ).fetchall()
        }
        before_photo, after_photo = photos.get(pair["before_id"]), photos.get(pair["after_id"])
        identical = before_photo and after_photo and before_photo["sha256"] == after_photo["sha256"]
        before = image_url(db, before_photo)
        after = before if identical else image_url(db, after_photo)
        known_defects = db.execute(
            """SELECT d.angle,left(d.description, 800) AS description,d.status
               FROM equipment_defects d
               JOIN rental_items ri ON ri.equipment_id=d.equipment_id
               JOIN inspections i ON i.item_id=ri.id
               WHERE i.id=%s AND d.detected_at<i.created_at
               ORDER BY (d.angle=%s) DESC,(d.status<>'repaired') DESC,d.detected_at DESC LIMIT 20""",
            (job["inspection_id"], pair["angle"]),
        ).fetchall() if before and after and not identical else []
    provider_started = monotonic()
    use_provider = bool(before and after and not identical)
    try:
        if identical and before:
            return Finding(
                status="no_obvious_change", description="Снимки совпадают.", location="",
            )
        return compare(before, after, job["model"], known_defects)
    finally:
        log.info(
            "comparison_pair_timing id=%s preparation_ms=%d provider_ms=%d used_provider=%s",
            job["id"], (provider_started - started) * 1000,
            (monotonic() - provider_started) * 1000 if use_provider else 0, use_provider,
        )


def save_comparison_finding(job, pair, finding):
    with connect() as db:
        current = db.execute(
            "SELECT id FROM ai_jobs WHERE id=%s AND started_at=%s AND state='running' FOR UPDATE",
            (job["id"], job["started_at"]),
        ).fetchone()
        if not current:
            return False
        db.execute(
            """INSERT INTO ai_findings(id,job_id,angle,before_id,after_id,status,description,location)
               VALUES (%s,%s,%s,%s,%s,%s,%s,%s)""",
            (uid(), job["id"], pair["angle"], pair["before_id"], pair["after_id"],
             finding.status, finding.description, finding.location),
        )
        return True


def comparison_job():
    job = claim("ai_jobs", "id")
    if not job:
        return False
    try:
        with connect() as db:
            completed = {
                (row["angle"], row["before_id"], row["after_id"])
                for row in db.execute(
                    "SELECT angle,before_id,after_id FROM ai_findings WHERE job_id=%s", (job["id"],),
                ).fetchall()
            }
        pending = [
            pair for pair in job["pairs"]
            if (pair["angle"], pair["before_id"], pair["after_id"]) not in completed
        ]
        had_failures = False
        with ThreadPoolExecutor(max_workers=4) as executor:
            tasks = {executor.submit(compare_pair, job, pair): pair for pair in pending}
            for task in as_completed(tasks):
                try:
                    finding = task.result()
                except Exception as exc:
                    had_failures = True
                    log.warning("comparison_pair_failed id=%s failure=%s", job["id"], type(exc).__name__)
                    continue
                if not save_comparison_finding(job, tasks[task], finding):
                    return True

        if had_failures:
            failed("ai_jobs", "id", job)
        else:
            with connect() as db:
                db.execute(
                    """UPDATE ai_jobs SET state='ready',finished_at=now(),error=NULL
                       WHERE id=%s AND started_at=%s AND state='running'""",
                    (job["id"], job["started_at"]),
                )
    except Exception as exc:
        log.error("comparison_failed id=%s failure=%s", job["id"], type(exc).__name__)
        failed("ai_jobs", "id", job)
    return True


def loop(process):
    while True:
        try:
            if not process():
                sleep(1)
        except Exception as exc:
            log.error("worker_unavailable failure=%s", type(exc).__name__)
            sleep(5)


def comparison_loop():
    while True:
        try:
            with connect() as listener:
                listener.autocommit = True
                listener.execute("LISTEN rentriv_ai_jobs")
                while True:
                    if not comparison_job():
                        for _ in listener.notifies(timeout=1, stop_after=1):
                            pass
        except Exception as exc:
            log.error("worker_unavailable failure=%s", type(exc).__name__)
            sleep(5)


def main():
    logging.basicConfig(level=logging.INFO)
    initialize_database()
    with ThreadPoolExecutor(max_workers=2) as executor:
        executor.submit(loop, document_job)
        executor.submit(comparison_loop)


if __name__ == "__main__":
    main()
