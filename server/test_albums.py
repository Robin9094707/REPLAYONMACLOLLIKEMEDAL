import asyncio
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from aiohttp.test_utils import TestClient, TestServer

# Relay configuration and clip storage are initialized at import time.
with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, {
    "SIMPLEX_CONFIG": str(Path(root) / "relay.json"),
    "SIMPLEX_CLIPS": str(Path(root) / "clips"),
}):
    import relay


class AlbumTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        config_file = Path(directory.name) / "relay.json"
        self.config = relay.Config(str(config_file))
        self.headers = {"Authorization": f"Bearer {self.config.password}"}
        self.store = relay.ClipStore(str(Path(directory.name) / "clips"))
        for target, value in (("clip_store", self.store), ("config", self.config)):
            patcher = patch.object(relay, target, value)
            patcher.start()
            self.addCleanup(patcher.stop)
        self.client = TestClient(TestServer(relay.build_app()))
        await self.client.start_server()
        self.addAsyncCleanup(self.client.close)
        self.clips = [await self.upload(name) for name in ("Minecraft", "Prism")]

    async def upload(self, name):
        async with self.client.post("/api/clips", data=b"clip bytes", headers={
            **self.headers, "X-Clip-Name": name, "X-Clip-Game": "Minecraft", "X-Clip-Created": "1780000000",
        }) as response:
            self.assertEqual(response.status, 201)
            return await response.json()

    async def mutate(self, method, path, body=None, status=200):
        async with self.client.request(method, path, json=body, headers=self.headers) as response:
            self.assertEqual(response.status, status, await response.text())
            return None if status == 204 else await response.json()

    async def test_membership_and_album_deletion_preserve_clips_and_links(self):
        a, b = self.clips
        first = await self.mutate("POST", "/api/albums", {"name": "Highlights", "add": [a["id"], b["id"]]}, 201)
        second = await self.mutate("POST", "/api/albums", {"name": "Archiv", "add": [a["id"]]}, 201)
        self.assertIsNone(first["shareUrl"])
        path = f"/api/albums/{first['id']}"
        shared = await self.mutate("PATCH", path, {"shared": True})
        url = shared["shareUrl"]
        async with self.client.session.get(url) as page:
            self.assertIn("Minecraft", await page.text())

        edited = await self.mutate("PATCH", path, {"remove": [a["id"]]})
        self.assertEqual(edited["clipIds"], [b["id"]])
        self.assertEqual(edited["shareUrl"], url)
        async with self.client.session.get(url) as page:
            self.assertNotIn(f"/c/{a['id']}?", await page.text())

        await self.mutate("DELETE", path, status=204)
        library = await self.mutate("GET", "/api/clips")
        self.assertEqual(set(c["id"] for c in library["clips"]), {a["id"], b["id"]})
        self.assertEqual(library["deleted"], [])
        self.assertEqual(library["albums"], [second])
        async with self.client.session.get(a["shareUrl"]) as response:
            self.assertEqual(response.status, 200)
        async with self.client.session.get(a["url"]) as response:
            self.assertEqual(await response.read(), b"clip bytes")
        async with self.client.session.get(url) as page:
            self.assertEqual(page.status, 404)

        reloaded = relay.ClipStore(self.store.dir)
        self.assertEqual(list(reloaded.albums), [second["id"]])
        self.assertEqual(len(reloaded.clips), 2)

    async def test_auth_atomic_creation_concurrent_updates_and_revoking(self):
        async with self.client.post("/api/albums", json={"name": "Privat"}) as response:
            self.assertEqual(response.status, 401)
        await self.mutate("POST", "/api/albums", {"name": "Broken", "add": ["invalid"]}, 404)
        self.assertEqual(self.store.albums, {})
        album = await self.mutate("POST", "/api/albums", {"name": "Gemeinsam"}, 201)
        path = f"/api/albums/{album['id']}"
        await asyncio.gather(*(self.mutate("PATCH", path, {"add": [clip["id"], clip["id"]]}) for clip in self.clips))
        shared = await self.mutate("PATCH", path, {"shared": True})
        self.assertCountEqual(shared["clipIds"], [clip["id"] for clip in self.clips])
        revoked = await self.mutate("PATCH", path, {"shared": False})
        self.assertIsNone(revoked["shareUrl"])
        new = await self.mutate("PATCH", path, {"shared": True})
        self.assertNotEqual(shared["shareUrl"], new["shareUrl"])
        async with self.client.session.get(shared["shareUrl"]) as response:
            self.assertEqual(response.status, 404)

        clip_id = self.clips[0]["id"]
        await self.mutate("DELETE", "/api/clips/" + clip_id)
        library = await self.mutate("GET", "/api/clips")
        self.assertNotIn(clip_id, library["albums"][0]["clipIds"])
        self.assertIn(clip_id, library["deleted"])

    async def test_country_and_language_fallback_for_clip_album_and_missing(self):
        clip = self.clips[0]
        album = await self.mutate("POST", "/api/albums", {"name": "<Album> {{TITLE}}", "add": [clip["id"]]}, 201)
        album = await self.mutate("PATCH", f"/api/albums/{album['id']}", {"shared": True})
        self.config.data["country_header"] = "X-Test-Country"
        for url, german, english in [
            (clip["shareUrl"], "Herunterladen", "Download"),
            (album["shareUrl"], "Geteiltes Album", "Shared album"),
            (str(self.client.make_url("/a/invalid")), "nicht mehr verfügbar", "no longer available"),
        ]:
            cases = [
                ("", {"X-Test-Country": "DE", "Accept-Language": "en"}, "de", german),
                ("", {"X-Test-Country": "AT", "Accept-Language": "de-DE"}, "en", english),
                ("", {"Accept-Language": "de;q=0.5, en;q=0.9"}, "en", english),
                ("", {"Accept-Language": "de-DE,en;q=0.7"}, "de", german),
                ("?lang=en", {"X-Test-Country": "DE"}, "en", english),
            ]
            for query, headers, language, label in cases:
                async with self.client.session.get(url + query, headers=headers) as response:
                    html = await response.text()
                    self.assertEqual(response.headers["Content-Language"], language)
                    self.assertIn("no-store", response.headers["Cache-Control"])
                    self.assertIn(label, html)
                    self.assertNotIn("<Album>", html)


if __name__ == "__main__":
    unittest.main()
