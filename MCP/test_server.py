"""Offline tests. The library, inbox, and all network replies are temporary."""
import base64
from contextlib import contextmanager
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import httpx
import server as s


A = "https://www.are.na/block/102"
X = "https://x.com/artist/status/100"
VIDEO = "https://video.twimg.com/ext_tw_video/100/pu/vid/clip.mp4?tag=1"


def image(key="102/original_abc.jpg"):
    raw = json.dumps(dict(bucket="arena_images", key=key)).encode()
    url = "https://images.are.na/" + base64.urlsafe_b64encode(raw).decode()
    return dict(type="Image", state="available", visibility="public", id=102,
                image=dict(small=dict(src=url), large=dict(src=url), width=1200, height=1500))


def post(url=VIDEO):
    return dict(tweet=dict(id="100", media=dict(videos=[dict(url=url)])))


class TestBridge(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        p = patch.multiple(s, ROOT=root, INDEX=root / ".library.json",
                           SUPPORT=root / "support", INBOX=root / "support/Inbox3",
                           _recent={}, _next_request={})
        p.start()
        self.addCleanup(p.stop)
        self.record = dict(id="a"*64, name="01.jpg", size="1200 × 1500", video=False,
                           source=A+"?tracking=private#Powder", related=[X+"?t=abc"], tags="alpine",
                           star=True, notes="early", analysis=dict(words=["snow"], colors=["blue"]))
        s.INDEX.write_text("[]")
        self.initial = s.INDEX.read_bytes()

    def test_search_and_preview(self):
        s.INDEX.write_text(json.dumps([self.record]))
        result = s.search_library("#powder BLUE alpine early snow", kind="image", favorites_only=True)
        self.assertEqual(result["total"], 1)
        self.assertEqual(result["results"][0]["source"], A)
        self.assertNotIn("private", str(result))
        self.assertEqual(s.search_library(kind="video")["total"], 0)
        with self.assertRaises(ValueError):
            s.preview_reference("../../.library.json")
        with self.assertRaises(ValueError):
            s.preview_reference("b"*64)
        (s.ROOT / ".thumbs").mkdir()
        path = s.ROOT / ".thumbs" / ("a"*64 + ".jpg")
        path.write_bytes(b"preview")
        self.assertIsNotNone(s.preview_reference("a"*64))
        path.unlink()
        path.symlink_to(s.INDEX)
        with self.assertRaises(ValueError):
            s.preview_reference("a"*64)

    @patch.object(s, "fetch_json")
    def test_saved_and_merged(self, fetch):
        s.INDEX.write_text(json.dumps([self.record]))
        urls = [A, A+"?from=elsewhere", "https://twitter.com/foo/status/100/video/1"]
        self.assertEqual([x["state"] for x in s.check_sources(urls)["results"]], ["saved"]*2)
        self.assertEqual([x["state"] for x in s.save_references(urls)["results"]], ["saved"]*2)
        fetch.assert_not_called()
        self.assertFalse(s.INBOX.exists())

    @patch.object(s, "fetch_json")
    def test_bad_inputs_do_not_queue(self, fetch):
        for url in ("http://x.com/u/status/1", X+"/../spam", "https://x.com.evil/u/status/123",
                    "https://are.na@other.local/block/1", "file:///x", "https://are.na/block/01"):
            with self.assertRaises(ValueError):
                s.save_references([A, url])
        for label in ("///", "#", "a b", "a"*49):
            with self.assertRaises(ValueError):
                s.save_references([X], label)
        for urls in ([], [X]*11):
            with self.assertRaises(ValueError):
                s.save_references(urls)
        with self.assertRaises(ValueError):
            s.list_arena_images("https://www.are.na/owner/../channel")
        fetch.assert_not_called()
        self.assertFalse(s.INBOX.exists())

    @patch.object(s, "fetch_json")
    def test_import_and_recheck(self, fetch):
        fetch.side_effect = [image(), post()]
        res = s.save_references([A+"?utm=test", X, X+"#x"], "#Sprint")
        self.assertEqual([r["state"] for r in res["results"]], ["queued","queued"])
        files = list(s.INBOX.glob("*.json"))
        self.assertEqual(len(files), 2)
        packets = [json.loads(f.read_bytes()) for f in files]
        self.assertIn(dict(page=X+"#Sprint", items=[dict(preview=VIDEO)]), packets)
        self.assertEqual(s.save_references([A])["results"][0]["state"], "pending")
        s._recent.clear()
        self.assertEqual(s.check_sources([X])["results"][0]["state"], "queued")
        self.assertEqual(s.INDEX.read_bytes(), self.initial)

    @patch.object(s, "fetch_json")
    def test_download_grace_period(self, fetch):
        fetch.return_value = post()
        s.save_references([X])
        next(s.INBOX.glob("*.json")).unlink()
        self.assertEqual(s.save_references([X])["results"][0]["state"], "pending")
        with patch("server.time.monotonic", return_value=s._recent["x:100"]+1):
            self.assertEqual(s.check_sources([X])["results"][0]["state"], "unconfirmed")
        fetch.assert_called_once()

    @patch.object(s, "fetch_json")
    def test_content_validation(self, fetch):
        for link, payload in [(A, dict(image(),visibility="private")), (A, dict(image(),id=4)),
                              (A, image("999/original_hijack.png")), (X,post("http://other/vid.mp4")),
                              (X,post("https://video.twimg.com.evil/clip.mp4")),
                              (X,dict(tweet=dict(id="100",media={}))), (X, {})]:
            fetch.return_value = payload
            self.assertEqual(s.save_references([link])["results"][0]["state"], "error")
        self.assertFalse(s.INBOX.exists())

    @patch.object(s, "fetch_json")
    def test_channel_page(self, fetch):
        fetch.return_value = dict(data=[dict(image(),visibility="private"), image(),dict(type="Link")],
                                  meta=dict(next_page=2))
        res = s.list_arena_images("https://www.are.na/alex/overhead")
        self.assertEqual(len(res["images"]), 1)
        self.assertEqual(res["images"][0]["url"], A)
        self.assertEqual(res["next_page"], 2)

    def test_rate_limit_blocks_follow_up(self):
        @contextmanager
        def limited(*args, **kwargs):
            yield httpx.Response(429, headers={"Retry-After":"30"})
        with patch.object(httpx,"stream",side_effect=limited) as get:
            res = s.save_references([A, "https://www.are.na/block/103"])
            self.assertTrue(all("Retry in" in r["reason"] for r in res["results"]))
            get.assert_called_once()
            self.assertFalse(s.INBOX.exists())


if __name__ == "__main__":
    unittest.main()
