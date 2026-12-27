from django.test import SimpleTestCase

# Change this import to the module where django_db_options.py was copied.
from django_db_options import build_database_options


class DatabaseTlsOptionTests(SimpleTestCase):
    def test_direct_connection_gets_tls_options(self):
        options = build_database_options(False, sslmode="verify-ca", sslrootcert="/certs/ca.crt")

        self.assertEqual(options["sslmode"], "verify-ca")
        self.assertEqual(options["sslrootcert"], "/certs/ca.crt")

    def test_pooled_connection_gets_no_tls_options(self):
        options = build_database_options(True, sslmode="verify-ca", sslrootcert="/certs/ca.crt")

        self.assertNotIn("sslmode", options)
        self.assertNotIn("sslrootcert", options)

    def test_empty_values_are_left_to_libpq(self):
        options = build_database_options(False)

        self.assertNotIn("sslmode", options)
        self.assertNotIn("sslrootcert", options)
