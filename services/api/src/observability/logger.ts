export type StructuredLogEntry = {
  level: "info" | "error";
  time: string;
  request_id: string;
  rede_id: string | null;
  loja_id: string | null;
  method: string;
  url: string;
  status_code: number;
  latency_ms: number;
};

export type LogSink = (entry: StructuredLogEntry) => void;

export const stdoutJsonLogSink: LogSink = (entry) => {
  process.stdout.write(`${JSON.stringify(entry)}\n`);
};
