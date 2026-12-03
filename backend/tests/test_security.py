import base64
import hashlib
import unittest
from io import BytesIO

from fastapi import HTTPException
from PIL import Image

from backend.rentriv.core.security import PASSWORD_VERSION, new_password, password_hash, password_matches
from backend.rentriv.feature.inspections import validated_photo


class SecurityTest(unittest.TestCase):
    def test_new_password_requires_eight_characters_a_digit_and_a_special_character(self):
        for password in ("Abcd1!?", "Abcdefg!", "Abcdefg1", "Abcd 1ef"):
            with self.subTest(password=password), self.assertRaises(HTTPException) as error:
                new_password(password)
            self.assertEqual(error.exception.status_code, 422)
            self.assertEqual(error.exception.detail["code"], "weak_password")
        for password in ("Abcdef1!", "Абвгде1,", "Abcdef1?", "LongerPassword7_"):
            with self.subTest(password=password):
                self.assertEqual(new_password(password), password)

    def test_password_hash_supports_both_versions(self):
        password = "example-test-password"
        salt = "0" * 32
        legacy = salt + "$" + hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), 320000).hex()
        current = password_hash(password)
        self.assertTrue(current.startswith(PASSWORD_VERSION + "$"))
        for stored in (legacy, current):
            self.assertTrue(password_matches(password, stored))
            self.assertFalse(password_matches("different-test-password", stored))

    def test_photo_metadata_removed_and_orientation_preserved(self):
        source = BytesIO()
        with Image.new("RGB", (380, 240), "#102d3b") as image:
            metadata = Image.Exif()
            metadata[274] = 6
            metadata[270] = "Private capture description"
            image.save(source, "JPEG", exif=metadata)
        content, mime = validated_photo(base64.b64encode(source.getvalue()).decode())
        self.assertEqual(mime, "image/jpeg")
        with Image.open(BytesIO(content)) as image:
            self.assertEqual(image.size, (240, 380))
            self.assertFalse(image.getexif())
