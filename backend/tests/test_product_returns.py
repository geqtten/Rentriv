import base64
import os
import unittest
from io import BytesIO
from time import monotonic, sleep
from uuid import uuid4

from PIL import Image

from test_workflow import BASE, PASSWORD, request


@unittest.skipUnless(BASE, "Set TEST_API_URL for a disposable database instance")
class ProductReturnsTest(unittest.TestCase):
    def call(self, path, method="GET", body=None, session=None, key=None, expected=200):
        status, content = request(path, method, body, session, key)
        self.assertEqual(status, expected, content)
        return content

    def owner(self):
        return self.call("/auth/register", "POST", {
            "email": uuid4().hex + "@example.test", "password": PASSWORD,
            "organization": "Магазин", "name": "Владелец",
        })

    def test_category_has_independent_fields_and_order_return_workflow(self):
        owner = self.owner()
        outsider = self.owner()
        point = self.call("/locations", session=owner)[0]["id"]
        payload = {
            "name": "Одежда",
            "fields": [
                {"label": "Размер", "kind": "text", "required": True},
                {"label": "Вес", "kind": "number", "required": False},
                {"label": "Пломба", "kind": "boolean", "required": False},
            ],
        }
        category = self.call("/categories", "POST", payload, owner, "category-1")
        self.assertEqual(category, self.call("/categories", "POST", payload, owner, "category-1"))
        self.assertEqual(self.call("/templates", session=owner), [])
        self.assertEqual(self.call("/categories", session=outsider), [])
        size, weight, seal = [field["id"] for field in category["fields"]]
        product = {"location_id": point, "category_id": category["id"], "name": "Куртка", "sku": "JACKET-M"}
        self.call("/equipment", "POST", product, owner, expected=422)
        self.call("/equipment", "POST", {**product, "attributes": {size: "M", weight: "2.5"}}, owner, expected=422)
        item = self.call("/equipment", "POST", {**product, "attributes": {size: "M", weight: 2.5, seal: False}}, owner)
        self.assertTrue(item["inventory_no"].startswith("PRD-"))
        self.assertEqual(item["attributes"], {size: "M", weight: 2.5, seal: False})
        self.assertEqual(self.call("/equipment?q=JACKET-M", session=owner)[0]["id"], item["id"])
        self.assertEqual(
            [result["id"] for result in self.call("/equipment?category=" + category["id"], session=owner)],
            [item["id"]],
        )
        self.assertEqual(self.call("/equipment?category=unrelated", session=owner), [])
        self.call("/categories/" + category["id"], "PATCH", {"fields": []}, owner, expected=409)

        renamed = self.call("/categories/" + category["id"], "PATCH", {"name": "Верхняя одежда"}, owner)
        self.assertEqual(renamed["name"], "Верхняя одежда")
        self.assertEqual(self.call("/equipment/" + item["id"], session=owner)["category"], renamed["name"])

        rental_template = self.call("/templates", "POST", {
            "category_id": category["id"], "angles": ["Товар при выдаче"], "checklist": [], "kit": [],
        }, owner)
        return_template = self.call("/templates", "POST", {
            "category_id": category["id"], "workflow": "order_return", "angles": ["Товар", "Упаковка"],
            "checklist": ["Состояние проверено"], "kit": [],
        }, owner)
        self.assertEqual((rental_template["version"], return_template["version"]), (1, 1))
        self.assertEqual(len(self.call("/workspace", session=owner)["categories"]), 1)

        # An order return can reference a product while a separate rental reserves the unit.
        rental = self.call("/rentals", "POST", {"equipment_ids": [item["id"]]}, owner)
        self.assertEqual(rental["kind"], "rental")
        order = {"order_ref": "ORDER-123", "equipment_id": item["id"], "quantity": 3}
        self.call("/order-returns", "POST", order, outsider, expected=404)
        draft = self.call("/order-returns", "POST", order, owner, "order-1")
        self.assertEqual(draft, self.call("/order-returns", "POST", order, owner, "order-1"))
        self.assertEqual(draft, self.call("/order-returns", "POST", order, owner, "order-2"))
        self.call("/order-returns", "POST", {**order, "quantity": 2}, owner, expected=409)

        path = "/inspections/" + draft["id"]
        result = self.call(path, session=owner)
        self.assertEqual((result["kind"], result["quantity"], result["external_ref"]), ("order_return", 3, "ORDER-123"))
        self.assertEqual(result["angles"], ["Товар", "Упаковка"])
        self.assertIsNone(result["before_id"])
        self.call(path + "/confirm", "POST", {"revision": result["revision"]}, owner, expected=422)

        buffer = BytesIO()
        Image.new("RGB", (380, 240), "#102d3b").save(buffer, "PNG")
        image = base64.b64encode(buffer.getvalue()).decode()
        result = self.call(path, "PATCH", {
            "revision": result["revision"], "checklist": {"Состояние проверено": "yes"},
            "notes": "Упаковка вскрыта.",
        }, owner)
        for angle in ["Товар", "Упаковка"]:
            result = self.call(path + "/photos", "POST", {"revision": result["revision"], "angle": angle, "data": image}, owner)
        result = self.call(path + "/confirm", "POST", {"revision": result["revision"]}, owner, "confirmation")
        self.assertEqual(result["status"], "confirmed")
        self.assertEqual(self.call("/equipment/" + item["id"], session=owner)["status"], "reserved")
        history = self.call("/operations?kind=order_return&q=ORDER-123", session=owner)
        self.assertEqual([entry["id"] for entry in history], [draft["id"]])

        until = monotonic() + 15
        status = 0
        while monotonic() < until:
            status, pdf = request(path + "/document", session=owner)
            if status == 200:
                break
            sleep(0.5)
        self.assertEqual(status, 200)
        self.assertTrue(pdf.startswith(b"%PDF-"))
        output = os.getenv("ORDER_RETURN_TEST_PDF")
        if output:
            with open(output, "wb") as file:
                file.write(pdf)

    def test_order_return_defaults_without_a_category_template(self):
        owner = self.owner()
        point = self.call("/locations", session=owner)[0]["id"]
        category = self.call("/categories", "POST", {"name": "Посуда"}, owner)
        item = self.call("/equipment", "POST", {
            "location_id": point, "category_id": category["id"], "name": "Чайник",
        }, owner)
        draft = self.call("/order-returns", "POST", {
            "order_ref": "ORDER-DEFAULT", "equipment_id": item["id"],
        }, owner)
        result = self.call("/inspections/" + draft["id"], session=owner)
        self.assertEqual(result["angles"], ["Товар"])
        self.assertEqual(result["template_version"], 0)
        self.assertEqual(self.call("/templates", session=owner), [])
