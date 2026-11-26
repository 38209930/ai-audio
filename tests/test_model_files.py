import argparse
import importlib.util
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("engine", ROOT / "apps/local-engine/engine_cli.py")
engine = importlib.util.module_from_spec(spec)
spec.loader.exec_module(engine)
from transcribe_course import resolve_model_argument


class ModelFilesTest(unittest.TestCase):
    def test_catalog_and_inference_share_the_manifest(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for model in engine.MODEL_CATALOG:
                path = root / model["dir"]
                path.mkdir()
                files = ["config.json", "model.bin", "tokenizer.json"]
                files += (["preprocessor_config.json", "vocabulary.json"]
                          if model["id"] == "large-v3" else ["vocabulary.txt"])
                for name in files:
                    (path / name).write_bytes(b"x")
                args = argparse.Namespace(model_dir=str(path))
                self.assertEqual(engine.model_dir(args), root)
                with patch.object(engine, "emit") as emit:
                    engine.model_status(args)
                item = next(x for x in emit.call_args.args[0]["models"] if x["id"] == model["id"])
                self.assertTrue(item["ready"])
                self.assertCountEqual(item["requiredFiles"], files)
                self.assertEqual(resolve_model_argument(str(path), False), str(path))
                (path / "model.bin").write_bytes(b"")
                self.assertEqual(engine.missing_model_files(path), ["model.bin"])
                with self.assertRaisesRegex(FileNotFoundError, "model.bin"):
                    resolve_model_argument(str(path), False)


if __name__ == "__main__":
    unittest.main()
