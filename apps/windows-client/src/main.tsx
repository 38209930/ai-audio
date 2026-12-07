import React from "react";
import ReactDOM from "react-dom/client";
import { invoke } from "@tauri-apps/api/core";
import { open } from "@tauri-apps/plugin-dialog";
import "./styles.css";

type Page = "home" | "tasks" | "models" | "help" | "updates" | "donate";

type GpuStatus = {
  available: boolean;
  message?: string;
  gpus: string[];
};

type ModelItem = {
  id: string;
  repo: string;
  name: string;
  purpose: string;
  hardware: string;
  size: string;
  targetDir: string;
  ready: boolean;
  missingFiles: string[];
  requiredFiles: string[];
  mirrorUrl: string;
  originalUrl: string;
};

type ModelStatus = {
  modelRoot: string;
  models: ModelItem[];
};

type VideoInfo = {
  path: string;
  fileName: string;
  format: string;
  sizeBytes: number;
  durationSeconds: number;
  durationText: string;
};

type TranscribeResult = {
  result: {
    outputDir: string;
    srt: string;
    transcriptMd: string;
    tutorialMd: string;
    implementationPlanMd: string;
    subtitleCount: number;
    durationSeconds: number;
    audioSegments: string[];
  };
  log: Array<Record<string, unknown>>;
  stderr: string;
};

type Settings = {
  modelDir: string;
  modelId: string;
  language: string;
  segmentSeconds: number | "";
  device: string;
  computeType: string;
};

const pages: Array<{ id: Page; label: string }> = [
  { id: "home", label: "首页" },
  { id: "tasks", label: "转写任务" },
  { id: "models", label: "模型管理" },
  { id: "help", label: "使用帮助" },
  { id: "updates", label: "版本更新" },
  { id: "donate", label: "捐助" },
];

const donateAssets = import.meta.glob("./assets/donate/*", {
  eager: true,
  query: "?url",
  import: "default",
}) as Record<string, string>;

function getDonateAsset(name: string) {
  return donateAssets[`./assets/donate/${name}`];
}

function formatBytes(value: number) {
  if (value > 1024 * 1024 * 1024) {
    return `${(value / 1024 / 1024 / 1024).toFixed(2)} GB`;
  }
  return `${(value / 1024 / 1024).toFixed(2)} MB`;
}

function eventLabel(event: string) {
  const labels: Record<string, string> = {
    prepare: "准备任务",
    extract_audio: "提取音频",
    split_audio: "切分音频",
    load_model: "加载模型",
    transcribe_segment: "转写片段",
    write_files: "写出文件",
    complete: "处理完成",
  };
  return labels[event] ?? event;
}

function App() {
  const [page, setPage] = React.useState<Page>("home");
  const [engineVersion, setEngineVersion] = React.useState("");
  const [gpu, setGpu] = React.useState<GpuStatus | null>(null);
  const [modelStatus, setModelStatus] = React.useState<ModelStatus | null>(null);
  const [video, setVideo] = React.useState<VideoInfo | null>(null);
  const [message, setMessage] = React.useState("");
  const [busy, setBusy] = React.useState(false);
  const [downloadBusy, setDownloadBusy] = React.useState("");
  const [modelCheckBusy, setModelCheckBusy] = React.useState(true);
  const [defaultModelDir, setDefaultModelDir] = React.useState("");
  const [result, setResult] = React.useState<TranscribeResult | null>(null);
  const [settings, setSettings] = React.useState<Settings>({
    modelDir: "",
    modelId: localStorage.getItem("ai-audio-model-id") ?? "large-v3",
    language: "zh",
    segmentSeconds: 600,
    device: "cuda",
    computeType: "float16",
  });

  const selectedModel = modelStatus?.models.find((item) => item.id === settings.modelId);

  function reportError(action: string, error: unknown) {
    setMessage(`${action}失败：${error instanceof Error ? error.message : String(error)}`);
  }

  React.useEffect(() => {
    async function boot() {
      try {
        const [version, defaultDir] = await Promise.all([
          invoke<string>("engine_version"),
          invoke<string>("default_model_dir"),
        ]);
        const storageKey = "ai-audio-custom-model-dir";
        const legacyKey = "ai-audio-model-dir";
        const legacy = localStorage.getItem(legacyKey);
        const legacyDefault = /(?:^|[\\/])AI-Audio-Windows-Portable[\\/]models[\\/]*$/i;
        const customDir = localStorage.getItem(storageKey) ??
          (legacy && !legacyDefault.test(legacy) && legacy !== defaultDir ? legacy : "");
        const available = customDir && await invoke<boolean>("model_directory_exists", { path: customDir });
        const modelDir = available ? customDir : defaultDir;
        setEngineVersion(version);
        setDefaultModelDir(defaultDir);
        setSettings((current) => ({ ...current, modelDir }));
        localStorage.removeItem(legacyKey);
        if (available) {
          localStorage.setItem(storageKey, customDir);
        } else {
          localStorage.removeItem(storageKey);
          if (customDir) setMessage("原模型目录不可用，已切换到当前便携目录的 models。");
        }
        await Promise.all([refreshGpu(), refreshModels(modelDir)]);
      } catch (error) {
        reportError("初始化客户端", error);
      } finally {
        setModelCheckBusy(false);
      }
    }
    boot();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function refreshGpu() {
    const status = await invoke<GpuStatus>("gpu_status");
    setGpu(status);
    if (!status.available) setSettings((current) => ({ ...current, device: "cpu", computeType: "int8" }));
  }

  async function refreshModels(modelDir = settings.modelDir) {
    const status = await invoke<ModelStatus>("model_status", { modelDir });
    setModelStatus(status);
    return status;
  }

  async function scanModels() {
    setModelCheckBusy(true);
    try {
      const status = await refreshModels();
      const readyCount = status.models.filter((model) => model.ready).length;
      setMessage(readyCount ? `扫描完成，${readyCount} 个模型的必需文件齐全。` : "未找到文件齐全的模型，请核对卡片中的存放目录和缺失文件。");
    } catch (error) {
      reportError("扫描模型", error);
    } finally {
      setModelCheckBusy(false);
    }
  }

  async function changeModelDir(dir: string, custom: boolean) {
    const status = await invoke<ModelStatus>("model_status", { modelDir: dir });
    setSettings((current) => ({ ...current, modelDir: dir }));
    setModelStatus(status);
    if (custom) localStorage.setItem("ai-audio-custom-model-dir", dir);
    else localStorage.removeItem("ai-audio-custom-model-dir");
    setMessage("");
  }

  async function chooseModelDir() {
    setModelCheckBusy(true);
    try {
      const dir = await open({ directory: true, multiple: false });
      if (dir) await changeModelDir(dir, dir !== defaultModelDir);
    } catch (error) {
      reportError("选择模型目录", error);
    } finally {
      setModelCheckBusy(false);
    }
  }

  async function resetModelDir() {
    setModelCheckBusy(true);
    try {
      await changeModelDir(defaultModelDir, false);
    } catch (error) {
      reportError("恢复模型目录", error);
    } finally {
      setModelCheckBusy(false);
    }
  }

  async function chooseVideo() {
    setMessage("");
    try {
      const path = await open({
        multiple: false,
        filters: [{ name: "Video", extensions: ["mp4", "mkv", "mov", "webm", "avi", "flv"] }],
      });
      if (!path) return;
      setVideo(null);
      setResult(null);
      setVideo(await invoke<VideoInfo>("probe_video", { video: path }));
    } catch (error) {
      reportError("读取视频", error);
    }
  }

  async function downloadModel(model: ModelItem) {
    setDownloadBusy(model.id);
    setMessage(`正在下载 ${model.name}（${model.size}），请保持网络连接。`);
    try {
      await invoke("download_model", { modelDir: settings.modelDir, modelId: model.id });
      const status = await refreshModels();
      if (!status.models.some((item) => item.id === model.id && item.ready)) {
        setMessage(`${model.name} 仍缺少必需文件，请按模型卡片提示补齐后重新扫描。`);
        return;
      }
      updateSetting("modelId", model.id);
      setMessage(`${model.name} 已下载并选中，可以开始转写。`);
    } catch (error) {
      const detail = (error instanceof Error ? error.message : String(error)).trim().split(/\r?\n/).pop() ?? "";
      setMessage(`未能下载并启用 ${model.name}。可重试，或在模型卡片打开文件列表，按手动放入说明操作。 ${detail}`);
    } finally {
      setDownloadBusy("");
    }
  }

  async function transcribe() {
    if (!video) {
      setMessage("请先选择视频文件。");
      return;
    }
    const { segmentSeconds } = settings;
    if (segmentSeconds === "" || !Number.isInteger(segmentSeconds) ||
      segmentSeconds < 1 || segmentSeconds > 600) {
      setMessage("切片秒数须为 1 至 600 的整数。");
      return;
    }
    if (!selectedModel?.ready) {
      setPage("models");
      setMessage("当前模型不完整，请先下载或手动放入模型文件。");
      return;
    }
    setBusy(true);
    setResult(null);
    setMessage("正在转写，处理期间请不要关闭客户端。");
    try {
      const data = await invoke<TranscribeResult>("transcribe_video", {
        options: {
          video: video.path,
          modelDir: settings.modelDir,
          modelId: settings.modelId,
          language: settings.language,
          segmentSeconds,
          device: settings.device,
          computeType: settings.computeType,
        },
      });
      setResult(data);
      setMessage("处理完成。");
    } catch (error) {
      setMessage(error instanceof Error ? error.message : String(error));
    } finally {
      setBusy(false);
    }
  }

  function setStableMode(enabled: boolean) {
    setSettings((current) => ({
      ...current,
      segmentSeconds: enabled ? 300 : 600,
      computeType: current.device === "cpu" ? "int8" : enabled ? "int8_float16" : "float16",
    }));
  }

  function updateSetting<K extends keyof Settings>(key: K, value: Settings[K]) {
    setSettings((current) => {
      const next = { ...current, [key]: value };
      if (key === "device" && value === "cpu") next.computeType = "int8";
      if (key === "modelId") {
        localStorage.setItem("ai-audio-model-id", String(value));
      }
      return next;
    });
  }

  return (
    <main className="app-shell">
      <aside className="sidebar">
        <div className="brand">AI Audio</div>
        {pages.map((item) => (
          <button
            key={item.id}
            className={item.id === page ? "nav-item active" : "nav-item"}
            onClick={() => setPage(item.id)}
          >
            {item.label}
          </button>
        ))}
      </aside>
      <section className="content">
        {message && <div className="banner" role="status">{message}</div>}
        {page === "home" && (
          <Home
            engineVersion={engineVersion}
            gpu={gpu}
            modelStatus={modelStatus}
            selectedModel={selectedModel}
            canScan={!!settings.modelDir && !modelCheckBusy && !downloadBusy}
            lastOutput={result?.result.outputDir}
            onRefreshGpu={() => refreshGpu().catch((error) => reportError("刷新硬件", error))}
            onRefreshModels={scanModels}
            onOpenModels={() => setPage("models")}
          />
        )}
        {page === "tasks" && (
          <Tasks
            busy={busy}
            video={video}
            settings={settings}
            selectedModel={selectedModel}
            result={result}
            onChooseVideo={chooseVideo}
            onOpenModels={() => setPage("models")}
            onTranscribe={transcribe}
            onStableMode={setStableMode}
            onOpenOutput={(path) => invoke("open_output_dir", { path }).catch((error) => reportError("打开输出目录", error))}
            onSetting={updateSetting}
          />
        )}
        {page === "models" && (
          <Models
            status={modelStatus}
            settings={settings}
            selectedModel={selectedModel}
            modelCheckBusy={modelCheckBusy}
            downloadBusy={downloadBusy}
            onChooseDir={chooseModelDir}
            onRefresh={scanModels}
            onResetDir={defaultModelDir ? resetModelDir : undefined}
            onOpenDir={(modelId) => invoke("open_model_dir", { modelDir: settings.modelDir, modelId: modelId ?? null }).catch((error) => reportError("打开模型目录", error))}
            onOpenLink={(url) => invoke("open_model_link", { url }).catch((error) => reportError("打开下载页", error))}
            onDownload={downloadModel}
            onModel={(modelId) => {
              updateSetting("modelId", modelId);
              setMessage("");
            }}
            onOpenTasks={() => setPage("tasks")}
          />
        )}
        {page === "help" && <Help onOpenModels={() => setPage("models")} />}
        {page === "updates" && <Updates />}
        {page === "donate" && <Donate />}
      </section>
    </main>
  );
}

function Home({
  engineVersion,
  gpu,
  modelStatus,
  selectedModel,
  canScan,
  lastOutput,
  onRefreshGpu,
  onRefreshModels,
  onOpenModels,
}: {
  engineVersion: string;
  gpu: GpuStatus | null;
  modelStatus: ModelStatus | null;
  selectedModel?: ModelItem;
  canScan: boolean;
  lastOutput?: string;
  onRefreshGpu: () => void;
  onRefreshModels: () => void;
  onOpenModels: () => void;
}) {
  const readyCount = modelStatus?.models.filter((item) => item.ready).length ?? 0;
  const modelText = selectedModel?.ready ? `${selectedModel.name} 已就绪`
    : !modelStatus ? "尚未读取模型状态"
    : readyCount ? `有 ${readyCount} 个可用模型，请到模型管理选择`
    : "首次转写前，请准备一个语音模型";
  return (
    <section>
      <h1>Windows 便携版视频转写工具</h1>
      <p>本地免登录使用，选择视频后生成 SRT 字幕、Markdown 时间轴文稿、图文教程和实施方案。</p>
      <div className="grid">
        <InfoCard title="引擎" text={engineVersion ? `本地 engine ${engineVersion}` : "正在检查本地 engine"} />
        <InfoCard
          title="模型"
          text={modelText}
        />
        <InfoCard title="硬件" text={gpu?.available ? gpu.gpus.join(" / ") : "未检测到 NVIDIA GPU，可切换 CPU 模式"} />
      </div>
      <div className="actions">
        <button onClick={onRefreshGpu}>刷新硬件</button>
        <button onClick={onRefreshModels} disabled={!canScan}>重新扫描模型</button>
        <button className="primary" onClick={onOpenModels}>{selectedModel?.ready ? "模型管理" : "准备转写模型"}</button>
      </div>
      {lastOutput && <PathBox title="最近输出目录" path={lastOutput} />}
    </section>
  );
}

function Tasks({
  busy,
  video,
  settings,
  selectedModel,
  result,
  onChooseVideo,
  onOpenModels,
  onTranscribe,
  onStableMode,
  onOpenOutput,
  onSetting,
}: {
  busy: boolean;
  video: VideoInfo | null;
  settings: Settings;
  selectedModel?: ModelItem;
  result: TranscribeResult | null;
  onChooseVideo: () => void;
  onOpenModels: () => void;
  onTranscribe: () => void;
  onStableMode: (enabled: boolean) => void;
  onOpenOutput: (path: string) => void;
  onSetting: <K extends keyof Settings>(key: K, value: Settings[K]) => void;
}) {
  const canRun = !!video && !!selectedModel?.ready && !busy;
  return (
    <section>
      <h1>转写任务</h1>
      <p>只显示原文件名、大小、格式和时长；不显示视频或图片预览。</p>
      <div className="task-layout">
        <div>
          <button className="primary" onClick={onChooseVideo} disabled={busy}>选择视频文件</button>
          {video ? (
            <div className="details">
              <div><strong>文件名</strong><span>{video.fileName}</span></div>
              <div><strong>格式</strong><span>{video.format}</span></div>
              <div><strong>大小</strong><span>{formatBytes(video.sizeBytes)}</span></div>
              <div><strong>时长</strong><span>{video.durationText}</span></div>
              <div><strong>路径</strong><span>{video.path}</span></div>
            </div>
          ) : (
            <div className="drop-zone">尚未选择视频</div>
          )}
        </div>
        <div className="settings-panel">
          <h2>参数</h2>
          <label htmlFor="task-model">当前模型</label>
          <input id="task-model" value={selectedModel?.ready ? selectedModel.name : "模型未就绪"} disabled />
          {!selectedModel?.ready && (
            <div className="actions">
              <button onClick={onOpenModels}>前往模型管理</button>
            </div>
          )}
          <label>语言代码</label>
          <input
            value={settings.language}
            placeholder="留空自动检测"
            onChange={(event) => onSetting("language", event.target.value)}
            disabled={busy}
          />
          <label>切片秒数</label>
          <input
            type="number"
            min={1}
            max={600}
            step={1}
            value={settings.segmentSeconds}
            onChange={(event) => onSetting("segmentSeconds", event.target.value === "" ? "" : event.target.valueAsNumber)}
            disabled={busy}
          />
          <label>设备</label>
          <select value={settings.device} onChange={(event) => onSetting("device", event.target.value)} disabled={busy}>
            <option value="cuda">cuda</option>
            <option value="cpu">cpu</option>
            <option value="auto">auto</option>
          </select>
          <label>计算精度</label>
          <select value={settings.computeType} onChange={(event) => onSetting("computeType", event.target.value)} disabled={busy}>
            <option value="float16">float16</option>
            <option value="int8_float16">int8_float16</option>
            <option value="int8">int8</option>
            <option value="float32">float32</option>
          </select>
          <label className="checkbox-row">
            <input type="checkbox"
              checked={settings.segmentSeconds === 300 &&
                settings.computeType === (settings.device === "cpu" ? "int8" : "int8_float16")}
              onChange={(event) => onStableMode(event.target.checked)} disabled={busy} />
            稳定模式
          </label>
          <button className="primary wide" onClick={onTranscribe} disabled={!canRun}>
            {busy ? "正在转写..." : "开始转写并生成文档"}
          </button>
        </div>
      </div>
      {result && <ResultPanel result={result} onOpenOutput={onOpenOutput} />}
    </section>
  );
}

function ResultPanel({ result, onOpenOutput }: { result: TranscribeResult; onOpenOutput: (path: string) => void }) {
  return (
    <div className="settings-panel result-panel">
      <h2>输出文件</h2>
      <PathBox title="输出目录" path={result.result.outputDir} onOpen={onOpenOutput} />
      <div className="file-grid">
        <PathBox title="SRT 字幕" path={result.result.srt} />
        <PathBox title="MD 时间轴文稿" path={result.result.transcriptMd} />
        <PathBox title="图文教程" path={result.result.tutorialMd} />
        <PathBox title="实施方案" path={result.result.implementationPlanMd} />
      </div>
      <p>复制或分享图文教程时，请一并保留同目录下的 <code>images/</code> 截图文件夹。</p>
      <h2>处理日志</h2>
      <ul className="log-list">
        {result.log.map((item, index) => (
          <li key={index}>{eventLabel(String(item.event ?? "event"))}</li>
        ))}
      </ul>
    </div>
  );
}

function Models({
  status,
  settings,
  selectedModel,
  modelCheckBusy,
  downloadBusy,
  onChooseDir,
  onRefresh,
  onResetDir,
  onOpenDir,
  onOpenLink,
  onDownload,
  onModel,
  onOpenTasks,
}: {
  status: ModelStatus | null;
  settings: Settings;
  selectedModel?: ModelItem;
  modelCheckBusy: boolean;
  downloadBusy: string;
  onChooseDir: () => void;
  onRefresh: () => void;
  onResetDir?: () => void;
  onOpenDir: (modelId?: string) => void;
  onOpenLink: (url: string) => void;
  onDownload: (model: ModelItem) => void;
  onModel: (modelId: string) => void;
  onOpenTasks: () => void;
}) {
  const models = status?.models ?? [];
  const readyModel = models.find((model) => model.ready);
  const starterModel = models.find((model) => model.id === "small");
  const modelRoot = status?.modelRoot ?? settings.modelDir;
  const modelActionsDisabled = modelCheckBusy || !!downloadBusy;
  return (
    <section>
      <h1>模型管理</h1>
      <p>便携包需要单独准备一个语音转写模型。模型就绪后可离线转写。</p>
      <div className="settings-panel">
        {selectedModel?.ready ? (
          <>
            <h2>{selectedModel.name} 已就绪</h2>
            <button className="primary" onClick={onOpenTasks}>前往转写任务</button>
          </>
        ) : readyModel ? (
          <>
            <h2>找到可用模型</h2>
            <p>{readyModel.name} 的必需文件齐全，可以直接使用。</p>
            <button className="primary" onClick={() => onModel(readyModel.id)} disabled={modelActionsDisabled}>使用 {readyModel.name}</button>
          </>
        ) : starterModel ? (
          <>
            <h2>首次使用推荐 {starterModel.name}</h2>
            <p>{starterModel.size}，支持 CPU。点击下方按钮可联网下载，下载并检查文件后会自动选中。</p>
            <button className="primary" onClick={() => onDownload(starterModel)} disabled={modelActionsDisabled}>
              {downloadBusy === starterModel.id ? "正在下载..." : `下载并使用 ${starterModel.name}`}
            </button>
          </>
        ) : (
          <p>{modelCheckBusy ? "正在扫描本地模型。" : "请重新扫描，查看支持的模型和文件状态。"}</p>
        )}
      </div>

      <div className="settings-panel">
        <h2>模型存放位置</h2>
        {modelRoot && <PathBox title="当前模型根目录" path={modelRoot} onOpen={() => onOpenDir()} />}
        <p>默认使用程序旁的 <code>models</code> 文件夹。已有模型时，可选择原模型根目录或标准模型子目录。</p>
        <div className="actions">
          <button onClick={onChooseDir} disabled={!onResetDir || modelActionsDisabled}>选择已有模型目录</button>
          <button onClick={onResetDir} disabled={!onResetDir || modelActionsDisabled}>恢复默认模型目录</button>
          <button onClick={onRefresh} disabled={!settings.modelDir || modelActionsDisabled}>重新扫描</button>
        </div>
        <details className="model-guide">
          <summary>手动下载或复制已有模型</summary>
          <ol>
            <li>打开对应模型卡片的“镜像文件列表”或“Hugging Face 文件列表”，按清单下载该版本的必需文件。<code>model.bin</code> 是数百 MB 至数 GB 的权重，请使用网页的下载按钮取得实际文件。</li>
            <li>在该卡片的“手动放入目录”中点击“打开目录”。把所有必需文件直接放到打开的同一层。若文件在压缩包或 <code>main</code> 子目录中，请提取到这一层。离线电脑可以从另一台电脑复制整套文件。</li>
            <li>回到这里点击“重新扫描”。模型显示“文件齐全”后，点击“使用”即可转写。</li>
          </ol>
        </details>
      </div>

      <div className="model-list">
        {models.map((model) => (
          <article key={model.id} className={model.ready ? "card model-card ready" : "card model-card"}>
            <div className="model-head">
              <div>
                <h2>{model.name}</h2>
                <p>{model.purpose}</p>
              </div>
              {model.ready && settings.modelId === model.id && <strong>当前使用</strong>}
            </div>
            <p>{model.size} · {model.hardware}</p>
            <PathBox title="手动放入目录" path={model.targetDir} onOpen={() => onOpenDir(model.id)} />
            <p>必需文件</p>
            <ul className="model-files">
              {model.requiredFiles.map((file) => <li key={file}><code>{file}</code></li>)}
            </ul>
            {model.ready ? (
              <p className="status success">文件齐全</p>
            ) : (
              <p className="status warning">缺失或为空：{model.missingFiles.join("、")}</p>
            )}
            <div className="actions">
              {model.ready ? (
                <button className="primary" onClick={() => onModel(model.id)} disabled={modelActionsDisabled || settings.modelId === model.id}>使用 {model.name}</button>
              ) : (
                <button className="primary" onClick={() => onDownload(model)} disabled={modelActionsDisabled}>
                  {downloadBusy === model.id ? "正在下载..." : "下载并使用"}
                </button>
              )}
              <button onClick={() => onOpenLink(model.mirrorUrl)}>镜像文件列表</button>
              <button onClick={() => onOpenLink(`${model.originalUrl}/tree/main`)}>Hugging Face 文件列表</button>
            </div>
          </article>
        ))}
      </div>
    </section>
  );
}

function Help({ onOpenModels }: { onOpenModels: () => void }) {
  return (
    <section>
      <h1>使用帮助</h1>
      <div className="settings-panel">
        <h2>视频格式和时长</h2>
        <p>支持 mp4、mkv、mov、webm、avi、flv。0-60 分钟可直接处理，超过 2 小时建议按章节拆分。</p>
      </div>
      <div className="settings-panel">
        <h2>硬件建议</h2>
        <p>NVIDIA GPU 推荐使用 cuda + float16；显存压力大时使用稳定模式。CPU 可用但速度明显更慢。</p>
      </div>
      <div className="settings-panel">
        <h2>首次使用</h2>
        <p>在“模型管理”中下载并使用推荐模型。已有模型或需要离线准备时，请查看同页的“手动下载或复制已有模型”。</p>
        <button onClick={onOpenModels}>前往模型管理</button>
      </div>
      <div className="settings-panel">
        <h2>WebView2</h2>
        <p>Windows 11 通常已内置 WebView2。如客户端无法打开，请安装 Microsoft Edge WebView2 Runtime。</p>
      </div>
    </section>
  );
}

function Updates() {
  return (
    <section>
      <h1>版本更新</h1>
      <p>便携版当前不强制联网检查更新。后续商业版会接入云端版本检查、更新说明和下载入口。</p>
    </section>
  );
}

function Donate() {
  return (
    <section>
      <h1>捐助</h1>
      <p>如果这个工具对你有帮助，可以通过微信捐助或关注公众号获取更新。</p>
      <div className="donate-grid">
        <QrCard title="微信收款码" src={getDonateAsset("wechat-pay.png")} />
        <QrCard title="公众号二维码" src={getDonateAsset("wechat-official-account.png")} />
      </div>
    </section>
  );
}

function QrCard({ title, src }: { title: string; src?: string }) {
  const [failed, setFailed] = React.useState(false);
  return (
    <article className="card qr-card">
      <h2>{title}</h2>
      {src && !failed ? (
        <img src={src} alt={title} onError={() => setFailed(true)} />
      ) : (
        <div className="qr-placeholder">二维码待配置</div>
      )}
    </article>
  );
}

function PathBox({ title, path, onOpen }: { title: string; path: string; onOpen?: (path: string) => void }) {
  return (
    <div className="path-box">
      <strong>{title}</strong>
      <span>{path}</span>
      {onOpen && <button onClick={() => onOpen(path)}>打开目录</button>}
    </div>
  );
}

function InfoCard({ title, text }: { title: string; text: string }) {
  return (
    <article className="card">
      <h2>{title}</h2>
      <p>{text}</p>
    </article>
  );
}

ReactDOM.createRoot(document.getElementById("root") as HTMLElement).render(<App />);
