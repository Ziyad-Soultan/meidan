"""Pure adapter boundary tests. Integration with real Hermes/MCP is exercised separately."""
import importlib.util
import unittest
from pathlib import Path

PLUGIN = Path(__file__).resolve().parents[2] / "clients/hermes/meidan_context/__init__.py"

def load():
    spec = importlib.util.spec_from_file_location("meidan_context_tested", PLUGIN)
    if spec is None or spec.loader is None:
        raise RuntimeError("Cannot load the Meidan adapter test target")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

class ContextFormatTests(unittest.TestCase):
    def test_registration_respects_native_prompt_section_limit(self):
        module=load()
        class Context:
            def register_system_prompt_section(inner, name, callback, **options):
                self.assertLessEqual(options["max_chars"],4000)
        module.register(Context())
    def test_startup_catalog_does_not_duplicate_transport_metadata(self):
        module=load()
        context=module.format_manifest({"schema_version":1,"skills":[{"id":"example-id","version":4,"name":"review","resource_uri":"meidan://pages/example-id?revision=4"}],"agents":[],"profile":None})
        self.assertNotIn("resource_uri",context)
        self.assertIn("example-id",context)
    def test_unwrap_native_mcp_envelope(self):
        module = load()
        result = module.decode_manifest({"ok": True, "result": '{"schema_version":1,"skills":[],"agents":[],"profile":null}'})
        self.assertEqual(result["schema_version"], 1)
    def test_truncated_catalog_is_not_presented_as_complete(self):
        module = load()
        with self.assertRaises(ValueError):
            module.decode_manifest({"ok":True,"truncated":True,"result":"partial"})
    def test_failed_connection_is_not_presented_as_context(self):
        module = load()
        with self.assertRaises(ValueError):
            module.decode_manifest({"ok":False,"error":"Unavailable"})
    def test_context_records_exact_skill_revisions_without_overriding_host_rules(self):
        module = load()
        context = module.format_manifest({"schema_version":1,"skills":[{"id":"example-id","version":4,"name":"review"}],"agents":[],"profile":None})
        self.assertIn('"version": 4', context)
        self.assertIn("host permissions", context)
        self.assertIn("example-id",context)
    def test_oversized_manifest_is_not_silently_truncated(self):
        module = load()
        with self.assertRaises(ValueError):
            module.format_manifest({"schema_version":1,"skills":[{"description":"x"*30000}],"agents":[],"profile":None})

if __name__ == "__main__":
    unittest.main()
