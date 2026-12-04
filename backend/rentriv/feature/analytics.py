from fastapi import APIRouter, Request

from ..core.database import connect
from ..core.http import fail
from ..core.security import actor, require_role

router = APIRouter()


@router.get("/analytics")
def analytics(request: Request, location: str = "", days: int = 30):
    if days not in (7, 30, 90):
        fail(422, "validation", "Выберите период 7, 30 или 90 дней.")
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner")
        if location and not db.execute("SELECT 1 FROM locations WHERE org_id=%s AND id=%s",
                                       (current["org_id"], location)).fetchone():
            fail(404, "not_found", "Точка проката не найдена.")
        return db.execute(
            """WITH period AS (
                   SELECT now()-make_interval(days=>%(days)s) AS start_at,now() AS end_at
               ), equipment_created AS (
                   SELECT entity_id,min(created_at) AS created_at FROM audit_events
                   WHERE org_id=%(org)s AND action='equipment.created' GROUP BY entity_id
               ), inventory AS (
                   SELECT e.id,p.start_at,p.end_at,greatest(p.start_at,c.created_at) AS tracked_from
                   FROM equipment e CROSS JOIN period p
                   LEFT JOIN equipment_created c ON c.entity_id=e.id
                   WHERE e.org_id=%(org)s AND (%(location)s='' OR e.location_id=%(location)s)
               ), item_history AS (
                   SELECT ri.id,ri.issued_at,ri.returned_at,e.start_at,e.end_at,e.tracked_from,
                          r.expected_return_at,l.timezone
                   FROM inventory e JOIN rental_items ri ON ri.equipment_id=e.id
                   JOIN rentals r ON r.id=ri.rental_id AND r.kind='rental'
                   JOIN locations l ON l.id=r.location_id WHERE ri.issued_at IS NOT NULL
               ), rental_totals AS (
                   SELECT count(*) FILTER (WHERE returned_at>=start_at) AS completed_returns,
                          count(*) FILTER (WHERE returned_at>=start_at AND
                              (returned_at AT TIME ZONE timezone)::date>expected_return_at) AS late_returns,
                          count(*) FILTER (WHERE returned_at IS NULL AND
                              (end_at AT TIME ZONE timezone)::date>expected_return_at) AS overdue_items,
                          coalesce(sum(extract(epoch FROM least(coalesce(returned_at,end_at),end_at)
                              -greatest(issued_at,tracked_from))) FILTER (
                                  WHERE coalesce(returned_at,end_at)>greatest(issued_at,tracked_from)),0)
                              AS rented_seconds
                   FROM item_history
               ), defect_totals AS (
                   SELECT count(*) FILTER (WHERE d.detected_at>=e.start_at) AS confirmed_defects,
                          count(DISTINCT i.item_id) FILTER (WHERE i.kind='return' AND
                              h.returned_at>=e.start_at) AS damaged_returns
                   FROM inventory e JOIN equipment_defects d ON d.equipment_id=e.id
                   LEFT JOIN inspections i ON i.id=d.inspection_id
                   LEFT JOIN item_history h ON h.id=i.item_id
               ), repair_ranges AS (
                   SELECT range_agg(tstzrange(greatest(d.repair_started_at,e.start_at),
                              least(coalesce(d.repaired_at,e.end_at),e.end_at))) AS ranges
                   FROM inventory e JOIN equipment_defects d ON d.equipment_id=e.id
                   WHERE d.repair_started_at IS NOT NULL AND
                       least(coalesce(d.repaired_at,e.end_at),e.end_at)>greatest(d.repair_started_at,e.start_at)
                   GROUP BY e.id
               ), repair_total AS (
                   SELECT coalesce(sum(extract(epoch FROM upper(t.slot)-lower(t.slot))),0) AS repair_seconds
                   FROM repair_ranges CROSS JOIN LATERAL unnest(ranges) AS t(slot)
               ), capacity AS (
                   SELECT count(*) AS equipment_count,
                       coalesce(sum(extract(epoch FROM end_at-tracked_from)),0) AS tracked_seconds
                   FROM inventory
               )
               SELECT equipment_count,completed_returns,late_returns,overdue_items,confirmed_defects,
                      damaged_returns,round(repair_seconds/3600,1)::float AS repair_hours,
                      round(100*rented_seconds/nullif(tracked_seconds,0),1)::float AS utilization
               FROM capacity CROSS JOIN rental_totals CROSS JOIN defect_totals CROSS JOIN repair_total""",
            {"org": current["org_id"], "location": location, "days": days},
        ).fetchone()
