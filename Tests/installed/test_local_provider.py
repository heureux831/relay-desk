import unittest

from local_provider import opencode_config, recall_reply


class NativeResumeTests(unittest.TestCase):
    def test_opencode_versioned_provider_settings(self):
        addr = "http://127.0.0.1:1234"
        legacy = opencode_config("1.19.6", addr)["provider"]["relay"]
        current = opencode_config("opencode v2.4.3", addr)["providers"]["relay"]
        self.assertEqual(legacy["options"]["baseURL"], addr + "/v1")
        self.assertEqual(current["settings"]["baseURL"], addr + "/v1")
        with self.assertRaises(ValueError):
            opencode_config("no version", addr)

    def test_recall_requires_both_previous_messages(self):
        word = "RELAY_CHECK_" + "9876abcd" * 4
        first = {"role":"user", "content":[{"type":"text", "text":"Remember this check word for my next turn: " + word}]}
        ack = {"role":"assistant", "content":"READY"}
        follow = {"role":"user", "content":"Repeat the check word from my previous message."}
        self.assertEqual(recall_reply([first]), "READY")
        self.assertEqual(recall_reply([first, ack, follow]), word)
        for history in ([follow], [ack, follow], [first, follow], [ack, first, follow]):
            self.assertEqual(recall_reply(history), "MISSING_PRIOR_TURN")
