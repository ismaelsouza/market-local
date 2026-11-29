import PDFDocument from "pdfkit";
import QRCode from "qrcode";
import { renderAprilTagMatrix, type AprilTagFamilyName } from "./apriltag3.js";

const PT_PER_CM = 72 / 2.54;
const A4_WIDTH_PT = 595.28;
const A4_HEIGHT_PT = 841.89;

export type PrintableAnchorItem = {
  id: string;
  codigo: string;
  tamanho_cm: number;
  familia: AprilTagFamilyName;
  tag_id: number;
};

function collectPdfBuffer(
  build: (doc: PDFKit.PDFDocument) => void,
): Promise<Uint8Array> {
  return new Promise((resolve, reject) => {
    const doc = new PDFDocument({
      size: "A4",
      margin: 0,
      compress: false,
      autoFirstPage: false,
    });
    const chunks: Buffer[] = [];
    doc.on("data", (chunk: Buffer) => chunks.push(chunk));
    doc.on("end", () => resolve(new Uint8Array(Buffer.concat(chunks))));
    doc.on("error", reject);
    build(doc);
    doc.end();
  });
}

function drawCropMarks(
  doc: PDFKit.PDFDocument,
  left: number,
  top: number,
  width: number,
  height: number,
): void {
  const markLen = 14;
  const right = left + width;
  const bottom = top + height;

  doc.save().lineWidth(0.75).strokeColor("#111315");
  // Superior esquerdo
  doc.moveTo(left - markLen, top).lineTo(left - 3, top).stroke();
  doc.moveTo(left, top - markLen).lineTo(left, top - 3).stroke();
  // Superior direito
  doc.moveTo(right + 3, top).lineTo(right + markLen, top).stroke();
  doc.moveTo(right, top - markLen).lineTo(right, top - 3).stroke();
  // Inferior esquerdo
  doc.moveTo(left - markLen, bottom).lineTo(left - 3, bottom).stroke();
  doc.moveTo(left, bottom + 3).lineTo(left, bottom + markLen).stroke();
  // Inferior direito
  doc.moveTo(right + 3, bottom).lineTo(right + markLen, bottom).stroke();
  doc.moveTo(right, bottom + 3).lineTo(right, bottom + markLen).stroke();
  doc.restore();
}

function drawPhysicalScaleRuler(
  doc: PDFKit.PDFDocument,
  centerX: number,
  y: number,
): void {
  const rulerWidthPt = 10 * PT_PER_CM;
  const startX = centerX - rulerWidthPt / 2;

  doc.save().lineWidth(1.0).strokeColor("#111315");
  doc.rect(startX, y, rulerWidthPt, 10).stroke();
  for (let cm = 1; cm < 10; cm++) {
    const x = startX + cm * PT_PER_CM;
    const tickH = cm === 5 ? 10 : 6;
    doc.moveTo(x, y).lineTo(x, y + tickH).stroke();
  }
  doc.restore();

  doc
    .font("Helvetica-Bold")
    .fontSize(9)
    .fillColor("#111315")
    .text(
      "Regua fisica de conferencia: 10,0 cm (imprima em 100% sem ajustar a pagina)",
      0,
      y + 14,
      { width: A4_WIDTH_PT, align: "center" },
    );
}

/**
 * Gera PDF A4 com 1 Ancora por pagina em escala fisica exata (`12 a 15 cm`),
 * borda branca obrigatoria, marcas de corte, seta TOPO, codigo e regua de `10,0 cm`.
 */
export async function generateAnchorsPdf(params: {
  redeNome: string;
  lojaCodigo: string;
  lojaNome: string;
  anchors: readonly PrintableAnchorItem[];
}): Promise<Uint8Array> {
  return collectPdfBuffer((doc) => {
    for (const anchor of params.anchors) {
      doc.addPage({ size: "A4", margin: 0 });

      const sizeLabel = anchor.tamanho_cm.toFixed(1).replace(".", ",");
      const tagUsefulPt = anchor.tamanho_cm * PT_PER_CM;
      const matrix = renderAprilTagMatrix(anchor.familia, anchor.tag_id);
      const totalCells = matrix.length;
      const innerCells = totalCells - 2;
      const cellPt = tagUsefulPt / innerCells;
      const outerBoxPt = cellPt * totalCells;

      const centerX = A4_WIDTH_PT / 2;
      const outerLeft = centerX - outerBoxPt / 2;
      const outerTop = 148;
      const usefulLeft = outerLeft + cellPt;
      const usefulTop = outerTop + cellPt;

      // Cabecalho tecnico da Loja
      doc
        .font("Helvetica")
        .fontSize(10)
        .fillColor("#525963")
        .text(
          `${params.redeNome} · ${params.lojaCodigo} ${params.lojaNome}`,
          0,
          44,
          { width: A4_WIDTH_PT, align: "center" },
        );

      // Seta TOPO obrigatoria indicando orientacao de colagem
      const arrowY = 98;
      doc.save().lineWidth(2).strokeColor("#111315");
      doc.moveTo(centerX, arrowY + 28).lineTo(centerX, arrowY).stroke();
      doc
        .moveTo(centerX - 8, arrowY + 10)
        .lineTo(centerX, arrowY)
        .lineTo(centerX + 8, arrowY + 10)
        .stroke();
      doc.restore();
      doc
        .font("Helvetica-Bold")
        .fontSize(12)
        .fillColor("#111315")
        .text("TOPO", 0, arrowY - 18, { width: A4_WIDTH_PT, align: "center" });

      // Borda branca externa obrigatoria e caixa fisica util exata em pt
      doc
        .save()
        .fillColor("#FFFFFF")
        .rect(outerLeft, outerTop, outerBoxPt, outerBoxPt)
        .fill()
        .restore();
      doc
        .save()
        .lineWidth(0.25)
        .strokeColor("#D5D2C7")
        .rect(usefulLeft, usefulTop, tagUsefulPt, tagUsefulPt)
        .stroke()
        .restore();

      drawCropMarks(doc, outerLeft, outerTop, outerBoxPt, outerBoxPt);

      // Matriz fiducial AprilTag 3 vetorial
      doc.save().fillColor("#000000");
      for (let r = 0; r < totalCells; r++) {
        const row = matrix[r];
        if (!row) continue;
        for (let c = 0; c < totalCells; c++) {
          if (row[c]) {
            doc.rect(
              outerLeft + c * cellPt,
              outerTop + r * cellPt,
              cellPt + 0.05,
              cellPt + 0.05,
            );
          }
        }
      }
      doc.fill().restore();

      // Codigo legivel e metadados de impressao
      const infoTop = outerTop + outerBoxPt + 16;
      doc
        .font("Helvetica-Bold")
        .fontSize(24)
        .fillColor("#111315")
        .text(anchor.codigo, 0, infoTop, {
          width: A4_WIDTH_PT,
          align: "center",
        });

      doc
        .font("Helvetica")
        .fontSize(11)
        .fillColor("#525963")
        .text(
          `${anchor.familia} · ID ${anchor.tag_id} · Lado util: ${sizeLabel} cm (impressao fosca sem brilho)`,
          0,
          infoTop + 28,
          { width: A4_WIDTH_PT, align: "center" },
        );

      drawPhysicalScaleRuler(doc, centerX, A4_HEIGHT_PT - 64);
    }
  });
}

/**
 * Gera cartaz A4 separado do QR Code opcional de entrada da `Loja`
 * com nome da `Rede`, nome da `Loja` e instrucoes curtas para o `Comprador`.
 */
export async function generateEntryPosterPdf(params: {
  redeNome: string;
  lojaCodigo: string;
  lojaNome: string;
  qrPayload: string;
}): Promise<Uint8Array> {
  const qr = QRCode.create(params.qrPayload, { errorCorrectionLevel: "M" });
  const moduleCount = qr.modules.size;
  const qrSizePt = 11 * PT_PER_CM;
  const quietPt = 16;
  const modulePt = qrSizePt / moduleCount;

  return collectPdfBuffer((doc) => {
    doc.addPage({ size: "A4", margin: 0 });
    const centerX = A4_WIDTH_PT / 2;

    doc
      .save()
      .fillColor("#111315")
      .rect(0, 0, A4_WIDTH_PT, 120)
      .fill()
      .restore();

    doc
      .font("Helvetica-Bold")
      .fontSize(13)
      .fillColor("#D4FF00")
      .text(params.redeNome.toUpperCase(), 48, 36, {
        width: A4_WIDTH_PT - 96,
        align: "center",
      });

    doc
      .font("Helvetica-Bold")
      .fontSize(24)
      .fillColor("#FFFFFF")
      .text(`${params.lojaCodigo} · ${params.lojaNome}`, 48, 62, {
        width: A4_WIDTH_PT - 96,
        align: "center",
      });

    doc
      .font("Helvetica-Bold")
      .fontSize(18)
      .fillColor("#111315")
      .text("Encontre Produtos rapidamente nesta Loja", 48, 165, {
        width: A4_WIDTH_PT - 96,
        align: "center",
      });

    const boxLeft = centerX - (qrSizePt + quietPt * 2) / 2;
    const boxTop = 215;
    doc
      .save()
      .lineWidth(1.5)
      .strokeColor("#111315")
      .fillColor("#FFFFFF")
      .rect(boxLeft, boxTop, qrSizePt + quietPt * 2, qrSizePt + quietPt * 2)
      .fillAndStroke()
      .restore();

    const qrLeft = boxLeft + quietPt;
    const qrTop = boxTop + quietPt;
    doc.save().fillColor("#111315");
    for (let r = 0; r < moduleCount; r++) {
      for (let c = 0; c < moduleCount; c++) {
        if (qr.modules.get(r, c)) {
          doc.rect(
            qrLeft + c * modulePt,
            qrTop + r * modulePt,
            modulePt + 0.05,
            modulePt + 0.05,
          );
        }
      }
    }
    doc.fill().restore();

    const stepsTop = boxTop + qrSizePt + quietPt * 2 + 34;
    doc
      .font("Helvetica-Bold")
      .fontSize(14)
      .fillColor("#111315")
      .text("Instrucoes para o Comprador", 64, stepsTop, {
        width: A4_WIDTH_PT - 128,
        align: "center",
      });

    doc
      .font("Helvetica")
      .fontSize(12)
      .fillColor("#252A30")
      .text(
        "1. Abra o aplicativo Wayfinder no celular.\n2. Aponte a camera para este QR Code na entrada da Loja para selecionar a unidade e baixar a Planta.\n3. Busque o Produto desejado e siga a orientacao ate a Posicao.",
        72,
        stepsTop + 28,
        { width: A4_WIDTH_PT - 144, align: "left", lineGap: 8 },
      );
  });
}
