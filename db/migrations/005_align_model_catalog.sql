INSERT INTO model_catalog (
  model_id,
  display_name,
  task,
  license,
  commercial_use,
  manual_download_url,
  required_files,
  recommended_hardware
) VALUES
(
  'Systran/faster-whisper-medium',
  'faster-whisper medium',
  'asr',
  'MIT',
  'allowed',
  'https://hf-mirror.com/Systran/faster-whisper-medium/tree/main',
  JSON_ARRAY('config.json', 'model.bin', 'tokenizer.json', 'vocabulary.txt'),
  'CPU or GPU'
),
(
  'Systran/faster-whisper-small',
  'faster-whisper small',
  'asr',
  'MIT',
  'allowed',
  'https://hf-mirror.com/Systran/faster-whisper-small/tree/main',
  JSON_ARRAY('config.json', 'model.bin', 'tokenizer.json', 'vocabulary.txt'),
  'CPU friendly; faster on NVIDIA GPU'
)
ON DUPLICATE KEY UPDATE
  display_name = VALUES(display_name),
  task = VALUES(task),
  license = VALUES(license),
  commercial_use = VALUES(commercial_use),
  manual_download_url = VALUES(manual_download_url),
  required_files = VALUES(required_files),
  recommended_hardware = VALUES(recommended_hardware);
