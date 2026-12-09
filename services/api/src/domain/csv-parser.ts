import { err, ok, type Result } from "../types/result.js";

type CsvDelimiter = "," | ";";

export interface ParsedCsvRow {
  readonly line: number;
  readonly values: string[];
}

interface ParsedCsvDocument {
  readonly delimiter: CsvDelimiter;
  readonly headers: string[];
  readonly rows: ParsedCsvRow[];
}

interface CsvParseError {
  readonly line: number;
  readonly reason: string;
}

function detectDelimiter(text: string): CsvDelimiter {
  let commaCount = 0;
  let semicolonCount = 0;
  let inQuotes = false;

  for (let i = 0; i < text.length; i++) {
    const ch = text.charAt(i);
    if (ch === '"') {
      if (inQuotes && text.charAt(i + 1) === '"') {
        i++;
      } else {
        inQuotes = !inQuotes;
      }
      continue;
    }
    if (!inQuotes && (ch === "\n" || ch === "\r")) {
      break;
    }
    if (!inQuotes) {
      if (ch === ",") commaCount++;
      if (ch === ";") semicolonCount++;
    }
  }

  return semicolonCount > commaCount ? ";" : ",";
}

/** Interpreta CSV RFC-4180 preservando numeros exatos de linha para relatorio de erros. */
function parseCsvDocument(
  rawContent: string,
): Result<ParsedCsvDocument, CsvParseError> {
  const clean = rawContent.startsWith("\uFEFF")
    ? rawContent.slice(1)
    : rawContent;

  if (clean.trim().length === 0) {
    return err({ line: 1, reason: "Planilha CSV vazia." });
  }

  const delimiter = detectDelimiter(clean);
  const parsedRows: ParsedCsvRow[] = [];

  let currentField = "";
  let currentRow: string[] = [];
  let rowStartLine = 1;
  let currentLine = 1;
  let inQuotes = false;
  let quoteStartedLine = 1;

  const pushCurrentRow = (): void => {
    currentRow.push(currentField);
    const hasContent = currentRow.some((cell) => cell.trim().length > 0);
    if (hasContent) {
      parsedRows.push({ line: rowStartLine, values: currentRow });
    }
    currentRow = [];
    currentField = "";
  };

  for (let i = 0; i < clean.length; i++) {
    const ch = clean.charAt(i);

    if (inQuotes) {
      if (ch === '"') {
        if (clean.charAt(i + 1) === '"') {
          currentField += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        if (ch === "\r") {
          if (clean.charAt(i + 1) === "\n") {
            i++;
          }
          currentField += "\n";
          currentLine++;
        } else {
          currentField += ch;
          if (ch === "\n") {
            currentLine++;
          }
        }
      }
      continue;
    }

    if (ch === '"') {
      if (currentField.trim().length > 0) {
        return err({
          line: currentLine,
          reason: "Aspas inesperadas fora do inicio da celula.",
        });
      }
      currentField = "";
      inQuotes = true;
      quoteStartedLine = currentLine;
      continue;
    }

    if (ch === delimiter) {
      currentRow.push(currentField);
      currentField = "";
      continue;
    }

    if (ch === "\r" || ch === "\n") {
      if (ch === "\r" && clean.charAt(i + 1) === "\n") {
        i++;
      }
      pushCurrentRow();
      currentLine++;
      rowStartLine = currentLine;
      continue;
    }

    currentField += ch;
  }

  if (inQuotes) {
    return err({
      line: quoteStartedLine,
      reason: "Aspas nao fechadas na planilha CSV.",
    });
  }

  if (currentField.length > 0 || currentRow.length > 0) {
    pushCurrentRow();
  }

  const headerRow = parsedRows[0];
  if (!headerRow) {
    return err({ line: 1, reason: "Cabecalho CSV ausente." });
  }

  const headers = headerRow.values.map((h) => h.trim().toLowerCase());
  return ok({
    delimiter,
    headers,
    rows: parsedRows.slice(1),
  });
}

type ParsedCsvTable = {
  delimiter: CsvDelimiter;
  headerIndex: Map<string, number>;
  rows: ParsedCsvRow[];
  readCell: (values: string[], col: string) => string;
};

type CsvTableFailure = {
  totalRows: number;
  error: CsvParseError;
};

export function parseCsvTable(
  rawContent: string,
  requiredHeaders: readonly string[],
): Result<ParsedCsvTable, CsvTableFailure> {
  const parsed = parseCsvDocument(rawContent);
  if (!parsed.success) {
    return err({ totalRows: 0, error: parsed.error });
  }

  const doc = parsed.data;
  const headerIndex = new Map<string, number>();
  doc.headers.forEach((header, idx) => {
    headerIndex.set(header, idx);
  });

  const missingHeaders = requiredHeaders.filter((h) => !headerIndex.has(h));
  if (missingHeaders.length > 0) {
    return err({
      totalRows: doc.rows.length,
      error: {
        line: 1,
        reason: `Cabecalho obrigatorio ausente: ${missingHeaders.join(", ")}.`,
      },
    });
  }

  return ok({
    delimiter: doc.delimiter,
    headerIndex,
    rows: doc.rows,
    readCell: (values: string[], col: string): string => {
      const idx = headerIndex.get(col);
      return idx === undefined ? "" : (values[idx] ?? "").trim();
    },
  });
}
