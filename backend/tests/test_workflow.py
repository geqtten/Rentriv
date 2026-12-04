"""Integration tests against an isolated Rentriv API and its background worker."""

import base64
import json
import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from io import BytesIO
from time import monotonic, sleep
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from uuid import uuid4

from PIL import Image, ImageDraw

BASE = os.environ.get("TEST_API_URL")
PASSWORD = "Rentriv1!"


def request(path, method="GET", body=None, session=None, key=None):
    headers = {"Content-Type": "application/json"}
    if session:
        headers.update({"Authorization": "Bearer " + session["access"], "X-Organization": session["organization"]})
    if key:
        headers["Idempotency-Key"] = key
    try:
        response = urlopen(Request(BASE + "/api" + path, headers=headers, method=method,
                                   data=json.dumps(body).encode() if body is not None else None), timeout=12)
    except HTTPError as error:
        response = error
    with response:
        payload = response.read()
        if response.headers.get("Content-Type", "").startswith("application/json"):
            payload = json.loads(payload)
        return response.status, payload


@unittest.skipUnless(BASE, "Set TEST_API_URL for a disposable database instance")
class WorkflowTest(unittest.TestCase):
    def call(self, path, method="GET", body=None, session=None, key=None, expected=200):
        status, result = request(path, method, body, session, key)
        self.assertEqual(status, expected, result)
        return result

    def owner(self):
        email = uuid4().hex + "@example.test"
        session = self.call("/auth/register", "POST", {
            "email": email, "password": PASSWORD, "organization": "Тест Прокат", "name": "Владелец Теста",
        })
        return email, session

    def test_roles_inspections_and_documents(self):
        email, owner = self.owner()
        self.call("/auth/login", "POST", {"email": email, "password": PASSWORD, "entry_role": "employee"}, expected=403)
        self.call("/auth/login", "POST", {"email": email, "password": PASSWORD, "entry_role": "owner"})
        _, outsider = self.owner()
        workspace = self.call("/workspace", session=owner)
        first = workspace["locations"][0]["id"]
        remote = self.call("/locations", "POST", {"name": "Другая точка"}, owner)["id"]
        invited_email = uuid4().hex + "@example.test"
        invite = self.call("/invitations", "POST", {
            "email": invited_email, "role": "operator", "location_ids": [first],
        }, owner)
        member = self.call("/auth/accept-invitation", "POST", {
            "name": "Сотрудник", "token": invite["token"], "password": PASSWORD,
        })
        self.call("/auth/accept-invitation", "POST", {
            "name": "Сотрудник", "token": invite["token"], "password": PASSWORD,
        }, expected=404)
        self.call("/auth/login", "POST", {"email": invited_email, "password": PASSWORD, "entry_role": "owner"}, expected=403)
        self.call("/auth/login", "POST", {"email": invited_email, "password": PASSWORD, "entry_role": "employee"})
        self.call("/templates", "POST", {"category": "Инструмент", "angles": ["Общий вид"],
                                       "checklist": ["Корпус цел"], "kit": ["Кейс"]}, owner)
        self.call("/templates", "POST", {"category": "Инструмент", "angles": ["Иной ракурс"]}, member, expected=403)

        def item(number, point=first, expected=200):
            return self.call("/equipment", "POST", {
                "location_id": point, "category": "Инструмент", "name": "Перфоратор", "inventory_no": number,
                "model": "Makita", "serial_no": "ABC-12", "kit": ["Ключ"],
            }, owner, expected=expected)

        unit1, unit2, restricted = item("EQ101"), item("EQ102"), item("EQ103", remote)
        item("eq101", expected=409)
        self.assertEqual(self.call("/qr/" + unit1["qr_token"], session=member)["id"], unit1["id"])
        self.call("/qr/" + restricted["qr_token"], session=member, expected=404)
        self.call("/equipment/" + unit1["id"], session=outsider, expected=404)
        selection = {"external_ref": "1042", "equipment_ids": [unit1["id"], unit2["id"]]}

        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(lambda key: request("/rentals", "POST", selection, member, key), ["one", "two"]))
        self.assertEqual(sorted(status for status, _ in outcomes), [200, 409], outcomes)
        winner_index = next(i for i, (status, _) in enumerate(outcomes) if status == 200)
        rental = outcomes[winner_index][1]
        duplicate = self.call("/rentals", "POST", selection, member, ["one", "two"][winner_index])
        self.assertEqual(rental["id"], duplicate["id"])

        stream = BytesIO()
        img = Image.new("RGB", (380, 240), "#102d3b")
        ImageDraw.Draw(img).rectangle((42, 38, 320, 198), fill="#79dfc0")
        img.save(stream, "PNG")
        encoded = base64.b64encode(stream.getvalue()).decode()

        def complete(inspection, expect_conflict=False, defect_photo=False):
            path = "/inspections/" + inspection
            snapshot = self.call(path, session=member)
            self.call(path + "/confirm", "POST", {"revision": snapshot["revision"]}, member, expected=422)
            data = {"revision": snapshot["revision"], "checklist": {"Корпус цел": "yes"},
                    "kit": {"Кейс": True, "Ключ": True}, "notes": "Проверено сотрудником"}
            changed = self.call(path, "PATCH", data, member, key="fields")
            self.assertEqual(changed["revision"], self.call(path, "PATCH", data, member, key="fields")["revision"])
            if expect_conflict:
                self.call(path, "PATCH", data, member, expected=409)
            shot = {"revision": changed["revision"], "angle": "Общий вид", "data": encoded, "source": "gallery"}
            one = self.call(path + "/photos", "POST", shot, member, key="photo")
            self.assertEqual(one, self.call(path + "/photos", "POST", shot, member, key="photo"))
            self.call("/photos/" + one["id"], session=outsider, expected=404)
            self.call("/photos/" + one["id"], expected=401)
            revision = one["revision"]
            if defect_photo:
                extra = self.call(path + "/photos", "POST", {**shot, "revision": revision, "angle": "Дефект 1"},
                                  member, key="defect-photo")
                revision = extra["revision"]
            confirmed = self.call(path + "/confirm", "POST", {"revision": revision}, member, key="confirm")
            self.assertEqual(confirmed["id"], self.call(path + "/confirm", "POST", {"revision": revision},
                                                        member, key="confirm")["id"])
            self.assertEqual(confirmed["status"], "confirmed")
            return confirmed

        issued = [complete(item["issue_id"], True) for item in rental["items"]]
        for index, item_row in enumerate(rental["items"]):
            stub = self.call(f"/rentals/{rental['id']}/items/{item_row['id']}/inspections", "POST", {"kind": "return"}, member)
            path = "/inspections/" + stub["id"]
            self.assertEqual(self.call(path, session=member)["before_id"], issued[index]["id"])
            if not os.environ.get("AI_API_KEY"):
                self.call(path + "/ai-jobs", "POST", {}, member, expected=503)
            done = complete(stub["id"], defect_photo=index == 0)
            self.assertEqual(len(done["before_photos"]), 1)
            current = self.call("/rentals/" + rental["id"], session=member)
            self.assertEqual(current["status"], "closed" if index == 1 else "partial")

        pdf_path = path + "/document"
        until = monotonic() + 22
        while monotonic() < until:
            status, content = request(pdf_path, session=member)
            if status == 200:
                break
            sleep(1)
        self.assertEqual(status, 200, content)
        self.assertTrue(content.startswith(b"%PDF-"))
        artifact = os.getenv("TEST_PDF_OUTPUT")
        if artifact:
            with open(artifact, "wb") as file:
                file.write(content)
        self.call(pdf_path, session=outsider, expected=404)
        share = self.call(pdf_path + "/links", "POST", {}, member)
        public = share["path"].removeprefix("/api")
        self.assertEqual(content, self.call(public))
        self.call(public + "/review", expected=404)
        review_link = self.call(pdf_path + "/review-links", "POST", {}, member)["path"]
        second_link = self.call(pdf_path + "/review-links", "POST", {}, member)["path"]
        self.assertEqual(self.call(path, session=member)["customer_review"]["decision"], "pending")
        page = self.call(review_link.removeprefix("/api"))
        self.assertIn("Согласен с актом".encode(), page)
        image_id = done["photos"][0]["id"]
        self.call(review_link.removeprefix("/api") + "/photos/" + image_id)
        other_photo = issued[0]["photos"][0]["id"]
        self.call(review_link.removeprefix("/api") + "/photos/" + other_photo, expected=404)

        def customer_response(link, decision, remarks=""):
            form = urlencode({"decision": decision, "remarks": remarks}).encode()
            return urlopen(Request(BASE + link, data=form, method="POST"), timeout=12)

        with customer_response(review_link, "remarks", "Скол <у ручки>") as customer_page:
            self.assertIn("Скол &lt;у ручки&gt;".encode(), customer_page.read())
        with customer_response(second_link, "accepted"):
            pass
        review = self.call(path, session=member)["customer_review"]
        self.assertEqual((review["decision"], review["remarks"]), ("remarks", "Скол <у ручки>"))
        self.assertIsNotNone(review["responded_at"])
        self.call(pdf_path + "/links", "DELETE", session=owner)
        self.call(public, expected=404)
        self.call(review_link.removeprefix("/api"), expected=404)
        with self.assertRaises(HTTPError) as revoked:
            customer_response(review_link, "accepted")
        self.assertEqual(revoked.exception.code, 404)
        self.assertEqual(self.call(path, session=member)["customer_review"], review)
        issued_path = "/inspections/" + issued[0]["id"]
        approval = self.call(issued_path + "/document/review-links", "POST", {}, member)["path"]
        with customer_response(approval, "accepted") as approved_page:
            self.assertIn("Акт подтверждён".encode(), approved_page.read())
        self.assertEqual(self.call(issued_path, session=member)["customer_review"]["decision"], "accepted")
        revision = self.call(path + "/corrections", "POST", {"reason": "Уточнить примечание"}, owner)
        new_path = "/inspections/" + revision["id"]
        corrected = self.call(new_path, session=owner)
        fixed = self.call(new_path + "/confirm", "POST", {"revision": corrected["revision"]}, owner)
        self.assertEqual(fixed["version"], 2)
        self.assertIsNone(self.call(new_path, session=owner).get("customer_review"))
        self.assertEqual(self.call(pdf_path, session=owner), content)
        events = self.call("/audit-events", session=owner)
        self.assertTrue(any(event["action"] == "inspection.corrected" for event in events))
        self.assertFalse(any(member["access"] in json.dumps(event) for event in events))

        defects = "/equipment/" + unit1["id"] + "/defects"
        defect_data = {"description": "Скол на корпусе", "angle": "Общий вид", "photos": [encoded]}
        defect = self.call(defects, "POST", defect_data, member, "new-defect")
        self.assertEqual(defect, self.call(defects, "POST", defect_data, member, "new-defect"))
        self.assertEqual(defect["photo_count"], 1)
        journal = self.call(defects, session=member)
        self.assertEqual(journal[0], defect)
        self.assertEqual(journal[1]["angle"], "Дефект 1")
        self.assertEqual(journal[1]["photo_count"], 1)
        self.call(defects, session=outsider, expected=404)
        defect_path = defects + "/" + defect["id"]
        self.assertTrue(self.call(defect_path + "/photos/0", session=member).startswith(b"\xff\xd8"))
        self.call(defect_path + "/photos/1", session=member, expected=404)
        self.call(defect_path, "PATCH", {"status": "in_repair"}, member, expected=403)
        repair = self.call(defect_path, "PATCH", {"status": "in_repair"}, owner)
        self.assertIsNotNone(repair["repair_started_at"])
        repaired = self.call(defect_path, "PATCH", {"status": "repaired"}, owner)
        self.assertIsNotNone(repaired["repaired_at"])
        self.call(defect_path, "PATCH", {"status": "open"}, owner, expected=409)
        self.call("/analytics", session=member, expected=403)
        metrics = self.call(f"/analytics?location={first}&days=7", session=owner)
        self.assertEqual(metrics["equipment_count"], 2)
        self.assertEqual(metrics["completed_returns"], 2)
        self.assertEqual(metrics["confirmed_defects"], 2)
        self.assertEqual(metrics["damaged_returns"], 1)
        self.assertEqual(self.call(f"/analytics?location={remote}", session=owner)["confirmed_defects"], 0)
        shared_again = self.call(pdf_path + "/links", "POST", {}, member)["path"].removeprefix("/api")
        pending_invite = self.call("/invitations", "POST", {
            "email": invited_email, "role": "operator", "location_ids": [first],
        }, owner)
        self.call("/members/" + member["user_id"], "PATCH", {"active": False}, owner)
        self.call("/workspace", session=member, expected=401)
        self.call("/auth/refresh", "POST", {"refresh": member["refresh"]}, expected=401)
        self.call("/auth/accept-invitation", "POST", {
            "token": pending_invite["token"], "password": PASSWORD,
        }, expected=404)
        self.call(shared_again, expected=404)
        rotated = self.call("/auth/refresh", "POST", {"refresh": owner["refresh"]})
        rotated["organization"] = owner["organization"]
        self.call("/workspace", session=rotated)
        self.call("/auth/refresh", "POST", {"refresh": owner["refresh"]}, expected=401)

    def test_demo_role_access(self):
        enabled = self.call("/demo")["enabled"]
        if not enabled:
            self.skipTest("Demo is disabled")
        owner = self.call("/demo", "POST", {"entry_role": "owner"})
        member = self.call("/demo", "POST", {"entry_role": "employee"})
        self.assertEqual(self.call("/workspace", session=owner)["profile"]["role"], "owner")
        result = self.call("/workspace", session=member)
        self.assertEqual(result["profile"]["role"], "operator")
        self.assertEqual(len(result["locations"]), 1)
        self.call("/members", session=member, expected=403)
        self.call("/operations", session=member)
        equipment = next(item for item in result["equipment"] if item.get("cover_key"))
        self.assertTrue(self.call("/equipment/" + equipment["id"] + "/cover", session=member).startswith(b"\xff\xd8"))
