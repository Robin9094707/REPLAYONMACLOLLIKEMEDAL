"""Relay regression tests with an isolated disk and real HTTP endpoints."""
import asyncio
import hashlib
import os
import tempfile
import unittest

from aiohttp.test_utils import TestClient, TestServer

_import_dir = tempfile.TemporaryDirectory()
_config = os.environ.get("SIMPLEX_CONFIG")
_clips = os.environ.get("SIMPLEX_CLIPS")
os.environ["SIMPLEX_CONFIG"] = os.path.join(_import_dir.name, "config.json")
os.environ["SIMPLEX_CLIPS"] = os.path.join(_import_dir.name, "clips")
try:
    import relay
finally:
    for key, value in (("SIMPLEX_CONFIG", _config), ("SIMPLEX_CLIPS", _clips)):
        if value is None:
            os.environ.pop(key, None)
        else:
            os.environ[key] = value


class GalleryTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.old_store = relay.clip_store
        self.addCleanup(setattr, relay, "clip_store", self.old_store)
        relay.clip_store = relay.ClipStore(self.temp.name)
        self.client = TestClient(TestServer(relay.build_app()))
        await self.client.start_server()
        self.addAsyncCleanup(self.client.close)
        self.headers = {"Authorization": f"Bearer {relay.config.password}"}
        self.data = b"simplex-test-replay-" * 64
        self.sha = hashlib.sha256(self.data).hexdigest()

    async def upload(self, payload=None):
        response = await self.client.post("/api/clips", data=self.data if payload is None else payload, headers={
            **self.headers, "Content-Type": "video/mp4", "X-Clip-Hash": self.sha,
            "X-Clip-Name": "Test-Clip", "X-Clip-Game": "Minecraft",
            "X-Clip-Created": "1700000000",
        })
        result = await response.json()
        self.assertEqual(response.status, 201, result)
        return result

    async def library(self):
        response = await self.client.get("/api/clips", headers=self.headers)
        self.assertEqual(response.status, 200)
        self.assertEqual(response.headers["Cache-Control"], "no-store")
        return await response.json()

    async def test_uploaded_clip_is_listed_playable_and_verifiable(self):
        clip = await self.upload()
        cid = clip["id"]
        snapshot = await self.library()
        self.assertEqual([c["id"] for c in snapshot["clips"]], [cid])
        self.assertEqual(snapshot["storage"]["count"], 1)
        proof = await self.client.get(f"/api/clips/hash/{self.sha}", headers=self.headers)
        self.assertEqual(proof.status, 200)
        self.assertEqual(proof.headers["Cache-Control"], "no-store")
        self.assertEqual((await proof.json())["id"], cid)
        head = await self.client.head(f"/v/{cid}.mp4")
        self.assertEqual(head.status, 200)
        self.assertEqual(int(head.headers["Content-Length"]), len(self.data))
        partial = await self.client.get(f"/v/{cid}.mp4", headers={"Range": "bytes=4-10"})
        self.assertEqual(partial.status, 206)
        self.assertEqual(await partial.read(), self.data[4:11])
        album = await self.client.post("/api/albums", json={"name": "Highlights", "add": [cid]}, headers=self.headers)
        self.assertIn(album.status, (200, 201))
        self.assertEqual((await album.json())["clipIds"], [cid])

    async def test_stale_index_is_not_proof_of_upload(self):
        first = await self.upload()
        path = relay.clip_store.video_path(first["id"])
        with open(path, "wb") as file:
            file.write(b"incomplete")
        proof = await self.client.get(f"/api/clips/hash/{self.sha}", headers=self.headers)
        self.assertEqual(proof.status, 404)
        second = await self.upload()
        self.assertNotEqual(first["id"], second["id"])
        duplicate = await self.upload()
        self.assertTrue(duplicate["duplicate"])
        self.assertEqual(duplicate["id"], second["id"])

    async def test_two_overlapping_uploads_store_one_video(self):
        both_reading = asyncio.Event()
        arrived = 0

        async def chunks():
            nonlocal arrived
            yield self.data[:20]
            arrived += 1
            if arrived == 2:
                both_reading.set()
            await asyncio.wait_for(both_reading.wait(), timeout=5)
            yield self.data[20:]

        first, second = await asyncio.gather(self.upload(chunks()), self.upload(chunks()))
        self.assertEqual(first["id"], second["id"])
        self.assertEqual((await self.library())["storage"]["count"], 1)
        self.assertEqual(sum(bool(clip.get("duplicate")) for clip in (first, second)), 1)

    async def test_delete_appears_in_next_snapshot_but_unrelated_clip_survives(self):
        doomed = await self.upload()
        self.data += b"new"
        self.sha = hashlib.sha256(self.data).hexdigest()
        keep = await self.upload()
        deleted = await self.client.delete(f"/api/clips/{doomed['id']}", headers=self.headers)
        self.assertEqual(deleted.status, 200)
        snapshot = await self.library()
        self.assertIn(doomed["id"], snapshot["deleted"])
        self.assertEqual([c["id"] for c in snapshot["clips"]], [keep["id"]])
