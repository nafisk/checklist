"""Check private aliases with a fictional Mac CLI."""
import copy
import json
import unittest
from unittest.mock import patch
import subprocess
from mcp import checklist


class AdapterTest(unittest.TestCase):
    def test_empty_arguments(self):
        ping = dict(jsonrpc="2.0", id=1, method="ping", params=None)
        self.assertEqual(checklist.handle(ping,[],{}),{})
        with patch.object(subprocess,"run") as run:
            run.return_value = subprocess.CompletedProcess([],0,b"none")
            self.assertFalse(checklist.invoke("checklist_status",None,["checklist_status"],{})["isError"])
            run.return_value = subprocess.CompletedProcess([],0,bytes([255]))
            self.assertTrue(checklist.invoke("checklist_status",None,["checklist_status"],{})["isError"])

    def test_safe_errors(self):
        with patch.object(subprocess, "run") as run:
            categories = ("Command failed", "Invalid input", "The list changed", "A proposal is pending",
                          "Review the day", "Open Checklist", "The list is busy")
            for code, category in enumerate(categories, 1):
                run.return_value = subprocess.CompletedProcess([],code,b"",b"/private/path")
                result = checklist.invoke("checklist_status",{},["checklist_status"],{})
                self.assertTrue(result["isError"])
                message = result["content"][0]["text"]
                self.assertNotIn("private",message)
                self.assertIn(category, message)

    def test_aliases(self):
        row = dict(id="private-1", title="Example", day="", done=False, time="")
        base = dict(version=1,baseRevision=2,selectionID="private-2",baseDigest="private-3",
                    groups=[[],[row],[]],date="2026-01-01",savedDate="2026-01-01")
        session = {}
        with patch.object(subprocess,"run") as run:
            with self.assertRaises(ValueError):
                checklist.invoke("checklist_base", {}, ["checklist_read","checklist_status"], session)
            run.assert_not_called()
            run.return_value = subprocess.CompletedProcess([],0,json.dumps(base).encode())
            result = checklist.invoke("checklist_base",{},list(checklist.TOOLS),session)
            text = result["content"][0]["text"]
            self.assertNotIn("private-", text)
            header = json.loads(text)
            request = dict(draft=header["draft"], agent="Test", changes=[
                dict(op="set",id=header["groups"][1][0]["id"],title="Updated",day=base["date"],time="",done=True)])
            args = {"proposal":request}
            run.return_value = subprocess.CompletedProcess([],0,b"pending")
            checklist.invoke("checklist_validate",args,list(checklist.TOOLS),session)
            draft = json.loads(run.call_args.kwargs["input"])
            self.assertEqual(draft["changes"][0]["id"],row["id"])
            self.assertEqual(draft["baseDigest"],base["baseDigest"])
            invalid = copy.deepcopy(args)
            invalid["proposal"]["draft"] = "old"
            with self.assertRaises(ValueError):
                checklist.invoke("checklist_propose",invalid,list(checklist.TOOLS),session)
            result = checklist.invoke("checklist_propose",args,list(checklist.TOOLS),session)
            self.assertFalse(result["isError"])
            self.assertFalse(session)
            run.reset_mock()
            with self.assertRaises(ValueError):
                checklist.invoke("checklist_propose",args,list(checklist.TOOLS),session)
            run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
