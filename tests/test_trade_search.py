"""Run from the project root with python -m unittest discover -s tests -p test_trade_search.py."""
import base64
import gzip
import unittest

from trade_search import LIMIT, ROOT, decode, encode


class TradeSearchTests(unittest.TestCase):
    def test_known_long_url(self):
        token = "H4sIAAAAAAAACpWR0WrDMAxF_-U-m7JubAX_SilBs5VM4NrBUgoh-N9HlpeUjkL1IokL56KrBWpkk8IvKKNJyfBQDlOl78Ro7k9X-PMCm0eGB-UIh16Scd0EifAYladYDlvrrBilLsnwY1ny0FVWUaMcGA43ShOvjlfJ8B-fzSGKroYRvqek3NwTai-VnwHfX-Ql6R8hx6-3FzFXyvSIOf133aVddgluyXa7fTcGMh5Kne8eRCGwaqnzoUoe0Nb6BWX31orKAQAA"
        filters = decode(ROOT + "Conquerors%20of%20Wraeclast/" + token)
        self.assertEqual([f["value"]["min"] for f in filters["stats"][0]["filters"]], [35, 2, 160, 175])
        url = encode("Test / league", filters)
        self.assertTrue(url.startswith(ROOT + "Test%20%2F%20league/H4sI"))
        self.assertEqual(decode(url), filters)

    def test_reject_invalid_inputs(self):
        large = base64.urlsafe_b64encode(gzip.compress(b"x" * (LIMIT + 1))).decode()
        for token in ["short", large]:
            with self.assertRaises(ValueError):
                decode(ROOT + "Standard/" + token)
        with self.assertRaises(ValueError):
            encode("Standard", {"query": {"stats": []}})
