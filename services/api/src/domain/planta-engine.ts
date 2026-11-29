import * as v from "valibot";

export const GRID_STEP_METERS = 0.25;
const CORRIDOR_STOP_OFFSET_METERS = 0.5;
const MIN_BLOCKING_CORRIDOR_METERS = 0.9;
const MIN_RECOMMENDED_CORRIDOR_METERS = 1.4;
const MAX_ANCHOR_STRETCH_METERS = 15.0;
const ENTRANCE_CLEARANCE_METERS = 0.75;
const EPS = 1e-6;

const OrthogonalAngleSchema = v.pipe(
  v.number(),
  v.integer(),
  v.check((deg) => deg % 90 === 0, "Rotacao deve ser multiplo de 90 graus"),
);

export const GeorreferenciamentoSchema = v.object({
  latitude: v.pipe(v.number(), v.minValue(-90), v.maxValue(90)),
  longitude: v.pipe(v.number(), v.minValue(-180), v.maxValue(180)),
  azimute: v.pipe(v.number(), v.minValue(0), v.ltValue(360)),
});

export const MetricPointSchema = v.object({
  x: v.number(),
  y: v.number(),
});

export const ReferenciaFundoSchema = v.object({
  storage_key: v.optional(v.string()),
  file_name: v.pipe(v.string(), v.trim(), v.minLength(1)),
  content_type: v.picklist(["image/png", "image/jpeg", "application/pdf"]),
  opacity: v.optional(v.pipe(v.number(), v.minValue(0.05), v.maxValue(1))),
  ponto_a_px: MetricPointSchema,
  ponto_b_px: MetricPointSchema,
  distancia_metros: v.pipe(v.number(), v.gtValue(0)),
  metros_por_pixel: v.pipe(v.number(), v.gtValue(0)),
});

const WalkableBoundaryBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("walkable_boundary"),
  x: v.number(),
  y: v.number(),
  width: v.pipe(v.number(), v.gtValue(0)),
  height: v.pipe(v.number(), v.gtValue(0)),
  label: v.optional(v.string()),
});

const OpeningBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("opening"),
  x: v.number(),
  y: v.number(),
  width: v.pipe(v.number(), v.gtValue(0)),
  rotation: OrthogonalAngleSchema,
  kind: v.picklist(["entrada_principal", "saida", "passagem"]),
  label: v.optional(v.string()),
});

const GondolaRunBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("gondola_run"),
  x: v.number(),
  y: v.number(),
  length: v.pipe(v.number(), v.gtValue(0)),
  depth: v.pipe(v.number(), v.gtValue(0)),
  rotation: OrthogonalAngleSchema,
  corredor: v.pipe(v.string(), v.trim(), v.minLength(1)),
  modulos: v.pipe(v.number(), v.integer(), v.minValue(1)),
  lados: v.picklist(["ambos", "esquerda", "direita"]),
  secao_id: v.optional(v.string()),
  removed_posicao_ids: v.optional(v.array(v.string())),
});

const FixtureBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("fixture_block"),
  x: v.number(),
  y: v.number(),
  width: v.pipe(v.number(), v.gtValue(0)),
  height: v.pipe(v.number(), v.gtValue(0)),
  rotation: OrthogonalAngleSchema,
  kind: v.picklist(["caixa", "balcao", "ilha", "pilar", "parede_interna"]),
  label: v.optional(v.string()),
});

const SectionBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("section"),
  x: v.number(),
  y: v.number(),
  width: v.pipe(v.number(), v.gtValue(0)),
  height: v.pipe(v.number(), v.gtValue(0)),
  nome: v.pipe(v.string(), v.trim(), v.minLength(1)),
  cor_hex: v.optional(v.string()),
});

const AnchorBlockSchema = v.object({
  id: v.pipe(v.string(), v.trim(), v.minLength(1)),
  type: v.literal("anchor"),
  codigo: v.pipe(v.string(), v.trim(), v.minLength(1)),
  x: v.number(),
  y: v.number(),
  rotation: OrthogonalAngleSchema,
  ativa: v.boolean(),
  tamanho_cm: v.optional(
    v.pipe(v.number(), v.minValue(12), v.maxValue(15)),
    14,
  ),
  familia: v.optional(
    v.picklist(["tagStandard41h12", "tag36h11"]),
    "tagStandard41h12",
  ),
  tag_id: v.optional(v.pipe(v.number(), v.integer(), v.minValue(0), v.maxValue(63))),
  label: v.optional(v.string()),
});

export const PlantaBlockSchema = v.variant("type", [
  WalkableBoundaryBlockSchema,
  OpeningBlockSchema,
  GondolaRunBlockSchema,
  FixtureBlockSchema,
  SectionBlockSchema,
  AnchorBlockSchema,
]);

export const PlantaDocumentSchema = v.object({
  schema_version: v.optional(v.pipe(v.number(), v.integer(), v.minValue(1)), 1),
  blocks: v.array(PlantaBlockSchema),
  georreferenciamento: v.optional(v.nullable(GeorreferenciamentoSchema)),
});

export type MetricPoint = v.InferOutput<typeof MetricPointSchema>;
export type GeorreferenciamentoAfim = v.InferOutput<typeof GeorreferenciamentoSchema>;
export type ReferenciaFundoCalibracao = v.InferOutput<typeof ReferenciaFundoSchema>;
export type PlantaBlock = v.InferOutput<typeof PlantaBlockSchema>;
export type WalkableBoundaryBlock = v.InferOutput<typeof WalkableBoundaryBlockSchema>;
export type OpeningBlock = v.InferOutput<typeof OpeningBlockSchema>;
export type GondolaRunBlock = v.InferOutput<typeof GondolaRunBlockSchema>;
export type FixtureBlock = v.InferOutput<typeof FixtureBlockSchema>;
export type AnchorBlock = v.InferOutput<typeof AnchorBlockSchema>;
export type PlantaDocument = v.InferOutput<typeof PlantaDocumentSchema>;

export type MetricRect = {
  x: number;
  y: number;
  width: number;
  height: number;
  left: number;
  top: number;
  right: number;
  bottom: number;
};

export type GeneratedPosicao = {
  id: string;
  gondola_id: string;
  codigo: string;
  corredor: string;
  lado: "esquerda" | "direita";
  secao_id: string | null;
  ponto: MetricPoint;
  parada: MetricPoint;
};

export type ValidationIssueCode =
  | "missingWalkableBoundary"
  | "obstacleOverlap"
  | "obstacleOutsideBoundary"
  | "missingMainEntrance"
  | "entranceBlocked"
  | "narrowCorridorBlocking"
  | "zeroActiveAnchors"
  | "unreachablePosicao"
  | "unreachableAnchor"
  | "narrowCorridorWarning"
  | "longStretchWithoutAnchor";

export type ValidationIssue = {
  severity: "error" | "warning";
  code: ValidationIssueCode;
  message: string;
  block_ids: string[];
  focus_point?: MetricPoint;
  measured_meters?: number;
};

export type ValidationReport = {
  can_publish: boolean;
  errors: ValidationIssue[];
  warnings: ValidationIssue[];
};

export function snapScalar(value: number): number {
  const scaled = value / GRID_STEP_METERS;
  const roundedSteps =
    scaled >= 0 ? Math.floor(scaled + 0.5) : Math.ceil(scaled - 0.5);
  const snapped = roundedSteps * GRID_STEP_METERS;
  return snapped === 0 ? 0 : snapped;
}

export function snapPositiveDimension(value: number): number {
  return Math.max(GRID_STEP_METERS, snapScalar(value));
}

export function snapPoint(point: MetricPoint): MetricPoint {
  return { x: snapScalar(point.x), y: snapScalar(point.y) };
}

export function normalizeOrthogonalAngle(degrees: number): number {
  const mod = ((degrees % 90) + 90) % 90;
  if (mod !== 0) {
    throw new RangeError(`Angulo deve ser multiplo de 90 graus: ${degrees}`);
  }
  const normalized = degrees % 360;
  return normalized < 0 ? normalized + 360 : normalized;
}

function makeRect(x: number, y: number, width: number, height: number): MetricRect {
  return {
    x,
    y,
    width,
    height,
    left: x,
    top: y,
    right: x + width,
    bottom: y + height,
  };
}

function rectsOverlap(a: MetricRect, b: MetricRect, epsilon = EPS): boolean {
  const overlapX = Math.min(a.right, b.right) - Math.max(a.left, b.left);
  const overlapY = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top);
  return overlapX > epsilon && overlapY > epsilon;
}

function rectContainsPoint(
  rect: MetricRect,
  point: MetricPoint,
  epsilon = EPS,
): boolean {
  return (
    point.x >= rect.left - epsilon &&
    point.x <= rect.right + epsilon &&
    point.y >= rect.top - epsilon &&
    point.y <= rect.bottom + epsilon
  );
}

export function snapBlock(block: PlantaBlock): PlantaBlock {
  switch (block.type) {
    case "walkable_boundary":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        width: snapPositiveDimension(block.width),
        height: snapPositiveDimension(block.height),
      };
    case "opening":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        width: snapPositiveDimension(block.width),
        rotation: normalizeOrthogonalAngle(block.rotation),
      };
    case "gondola_run":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        length: snapPositiveDimension(block.length),
        depth: snapPositiveDimension(block.depth),
        rotation: normalizeOrthogonalAngle(block.rotation),
        modulos: Math.max(1, Math.trunc(block.modulos)),
      };
    case "fixture_block":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        width: snapPositiveDimension(block.width),
        height: snapPositiveDimension(block.height),
        rotation: normalizeOrthogonalAngle(block.rotation),
      };
    case "section":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        width: snapPositiveDimension(block.width),
        height: snapPositiveDimension(block.height),
      };
    case "anchor":
      return {
        ...block,
        x: snapScalar(block.x),
        y: snapScalar(block.y),
        rotation: normalizeOrthogonalAngle(block.rotation),
        tamanho_cm: block.tamanho_cm ?? 14,
        familia: block.familia ?? "tagStandard41h12",
      };
  }
}

export function snapPlantaDocument(doc: PlantaDocument): PlantaDocument {
  return {
    schema_version: doc.schema_version,
    blocks: doc.blocks.map(snapBlock),
    ...(doc.georreferenciamento
      ? { georreferenciamento: doc.georreferenciamento }
      : {}),
  };
}

export function footprintOf(block: PlantaBlock): MetricRect {
  switch (block.type) {
    case "walkable_boundary":
    case "section":
      return makeRect(block.x, block.y, block.width, block.height);
    case "gondola_run": {
      const rot = normalizeOrthogonalAngle(block.rotation);
      const vertical = rot === 90 || rot === 270;
      return makeRect(
        block.x,
        block.y,
        vertical ? block.depth : block.length,
        vertical ? block.length : block.depth,
      );
    }
    case "fixture_block": {
      const rot = normalizeOrthogonalAngle(block.rotation);
      const vertical = rot === 90 || rot === 270;
      return makeRect(
        block.x,
        block.y,
        vertical ? block.height : block.width,
        vertical ? block.width : block.height,
      );
    }
    case "opening": {
      const rot = normalizeOrthogonalAngle(block.rotation);
      const vertical = rot === 90 || rot === 270;
      return makeRect(
        block.x,
        block.y,
        vertical ? GRID_STEP_METERS : block.width,
        vertical ? block.width : GRID_STEP_METERS,
      );
    }
    case "anchor":
      return makeRect(block.x, block.y, 0, 0);
  }
}

function computeModuleCoords(
  rect: MetricRect,
  length: number,
  rotation: number,
  lado: "esquerda" | "direita",
  fraction: number,
): { ponto: MetricPoint; parada: MetricPoint } {
  const isLeft = lado === "esquerda";
  switch (rotation) {
    case 0: {
      const px = rect.left + fraction * length;
      const faceY = isLeft ? rect.top : rect.bottom;
      const stopY = isLeft
        ? faceY - CORRIDOR_STOP_OFFSET_METERS
        : faceY + CORRIDOR_STOP_OFFSET_METERS;
      return {
        ponto: snapPoint({ x: px, y: faceY }),
        parada: snapPoint({ x: px, y: stopY }),
      };
    }
    case 180: {
      const px = rect.right - fraction * length;
      const faceY = isLeft ? rect.bottom : rect.top;
      const stopY = isLeft
        ? faceY + CORRIDOR_STOP_OFFSET_METERS
        : faceY - CORRIDOR_STOP_OFFSET_METERS;
      return {
        ponto: snapPoint({ x: px, y: faceY }),
        parada: snapPoint({ x: px, y: stopY }),
      };
    }
    case 90: {
      const py = rect.top + fraction * length;
      const faceX = isLeft ? rect.right : rect.left;
      const stopX = isLeft
        ? faceX + CORRIDOR_STOP_OFFSET_METERS
        : faceX - CORRIDOR_STOP_OFFSET_METERS;
      return {
        ponto: snapPoint({ x: faceX, y: py }),
        parada: snapPoint({ x: stopX, y: py }),
      };
    }
    case 270:
    default: {
      const py = rect.bottom - fraction * length;
      const faceX = isLeft ? rect.left : rect.right;
      const stopX = isLeft
        ? faceX - CORRIDOR_STOP_OFFSET_METERS
        : faceX + CORRIDOR_STOP_OFFSET_METERS;
      return {
        ponto: snapPoint({ x: faceX, y: py }),
        parada: snapPoint({ x: stopX, y: py }),
      };
    }
  }
}

export function generatePosicoes(document: PlantaDocument): GeneratedPosicao[] {
  const result: GeneratedPosicao[] = [];
  for (const rawBlock of document.blocks) {
    if (rawBlock.type !== "gondola_run") continue;
    const snapped = snapBlock(rawBlock);
    if (snapped.type !== "gondola_run") continue;

    const rect = footprintOf(snapped);
    const removedSet = new Set(snapped.removed_posicao_ids ?? []);
    const activeSides: ReadonlyArray<"esquerda" | "direita"> =
      snapped.lados === "ambos"
        ? ["esquerda", "direita"]
        : [snapped.lados];

    for (const lado of activeSides) {
      for (let index = 1; index <= snapped.modulos; index++) {
        const id = `${snapped.id}:${lado}:${index}`;
        if (removedSet.has(id)) continue;

        const fraction = (index - 0.5) / snapped.modulos;
        const coords = computeModuleCoords(
          rect,
          snapped.length,
          snapped.rotation,
          lado,
          fraction,
        );
        const ladoTag = lado === "esquerda" ? "E" : "D";
        const codigo = `${snapped.corredor}-${ladoTag}${String(index).padStart(2, "0")}`;

        result.push({
          id,
          gondola_id: snapped.id,
          codigo,
          corredor: snapped.corredor,
          lado,
          secao_id: snapped.secao_id ?? null,
          ponto: coords.ponto,
          parada: coords.parada,
        });
      }
    }
  }
  return result;
}

type ObstacleBox = { id: string; rect: MetricRect };

function isContainedInBoundaries(
  rect: MetricRect,
  boundaries: readonly MetricRect[],
): boolean {
  for (let y = rect.top + GRID_STEP_METERS / 2; y < rect.bottom; y += GRID_STEP_METERS) {
    for (let x = rect.left + GRID_STEP_METERS / 2; x < rect.right; x += GRID_STEP_METERS) {
      const sample = { x, y };
      if (!boundaries.some((wb) => rectContainsPoint(wb, sample))) {
        return false;
      }
    }
  }
  return true;
}

function corridorGapBetween(a: MetricRect, b: MetricRect): number | null {
  const dx = Math.max(0, Math.max(a.left - b.right, b.left - a.right));
  const dy = Math.max(0, Math.max(a.top - b.bottom, b.top - a.bottom));
  if (dx > EPS && dy > EPS) {
    const diag = Math.sqrt(dx * dx + dy * dy);
    return diag <= MIN_RECOMMENDED_CORRIDOR_METERS + EPS ? diag : null;
  }
  if (dx > EPS) return dx;
  if (dy > EPS) return dy;
  return null;
}

function wallClearanceForObstacle(
  obs: MetricRect,
  boundaries: readonly MetricRect[],
): number | null {
  const center = { x: obs.x + obs.width / 2, y: obs.y + obs.height / 2 };
  const host = boundaries.find((wb) => rectContainsPoint(wb, center));
  if (!host) return null;

  let minRelevantGap: number | null = null;
  const probeOffset = GRID_STEP_METERS / 2;
  const edgeChecks: ReadonlyArray<{
    gap: number;
    outsideProbe: MetricPoint;
  }> = [
    {
      gap: obs.left - host.left,
      outsideProbe: { x: host.left - probeOffset, y: center.y },
    },
    {
      gap: host.right - obs.right,
      outsideProbe: { x: host.right + probeOffset, y: center.y },
    },
    {
      gap: obs.top - host.top,
      outsideProbe: { x: center.x, y: host.top - probeOffset },
    },
    {
      gap: host.bottom - obs.bottom,
      outsideProbe: { x: center.x, y: host.bottom + probeOffset },
    },
  ];
  for (const check of edgeChecks) {
    const isInteriorSeam = boundaries.some((wb) =>
      rectContainsPoint(wb, check.outsideProbe),
    );
    if (isInteriorSeam) continue;

    if (check.gap > EPS && check.gap <= MIN_RECOMMENDED_CORRIDOR_METERS + EPS) {
      if (minRelevantGap === null || check.gap < minRelevantGap) {
        minRelevantGap = check.gap;
      }
    }
  }
  return minRelevantGap;
}

function recordClearanceIssue(
  gap: number,
  blockIds: string[],
  focusPoint: MetricPoint,
  errors: ValidationIssue[],
  warnings: ValidationIssue[],
): void {
  if (gap < MIN_BLOCKING_CORRIDOR_METERS - EPS) {
    errors.push({
      severity: "error",
      code: "narrowCorridorBlocking",
      message: `Passagem livre de ${gap.toFixed(2)} m menor que o minimo de 0,90 m.`,
      block_ids: blockIds,
      focus_point: focusPoint,
      measured_meters: gap,
    });
  } else if (gap <= MIN_RECOMMENDED_CORRIDOR_METERS + EPS) {
    warnings.push({
      severity: "warning",
      code: "narrowCorridorWarning",
      message: `Corredor estreito (${gap.toFixed(2)} m) entre 0,90 m e 1,40 m.`,
      block_ids: blockIds,
      focus_point: focusPoint,
      measured_meters: gap,
    });
  }
}

function entranceInteriorStrips(
  entrance: OpeningBlock,
  boundaries: readonly MetricRect[],
): MetricRect[] {
  const rot = normalizeOrthogonalAngle(entrance.rotation);
  const vertical = rot === 90 || rot === 270;
  const candidates = vertical
    ? [
        makeRect(entrance.x, entrance.y, ENTRANCE_CLEARANCE_METERS, entrance.width),
        makeRect(
          entrance.x - ENTRANCE_CLEARANCE_METERS,
          entrance.y,
          ENTRANCE_CLEARANCE_METERS,
          entrance.width,
        ),
      ]
    : [
        makeRect(entrance.x, entrance.y, entrance.width, ENTRANCE_CLEARANCE_METERS),
        makeRect(
          entrance.x,
          entrance.y - ENTRANCE_CLEARANCE_METERS,
          entrance.width,
          ENTRANCE_CLEARANCE_METERS,
        ),
      ];

  return candidates.filter((c) => boundaries.some((wb) => rectsOverlap(wb, c)));
}

class WalkableGrid {
  private constructor(
    private readonly minX: number,
    private readonly minY: number,
    private readonly cols: number,
    private readonly rows: number,
    private readonly walkable: boolean[],
  ) {}

  static build(
    boundaries: readonly MetricRect[],
    obstacles: readonly ObstacleBox[],
  ): WalkableGrid {
    let minX = Number.POSITIVE_INFINITY;
    let minY = Number.POSITIVE_INFINITY;
    let maxX = Number.NEGATIVE_INFINITY;
    let maxY = Number.NEGATIVE_INFINITY;

    for (const wb of boundaries) {
      if (wb.left < minX) minX = wb.left;
      if (wb.top < minY) minY = wb.top;
      if (wb.right > maxX) maxX = wb.right;
      if (wb.bottom > maxY) maxY = wb.bottom;
    }

    const cols = Math.max(1, Math.round((maxX - minX) / GRID_STEP_METERS));
    const rows = Math.max(1, Math.round((maxY - minY) / GRID_STEP_METERS));
    const walkable: boolean[] = new Array<boolean>(cols * rows).fill(false);

    for (let r = 0; r < rows; r++) {
      const cy = minY + (r + 0.5) * GRID_STEP_METERS;
      for (let c = 0; c < cols; c++) {
        const cx = minX + (c + 0.5) * GRID_STEP_METERS;
        const center = { x: cx, y: cy };
        if (!boundaries.some((wb) => rectContainsPoint(wb, center))) continue;
        if (obstacles.some((obs) => rectContainsPoint(obs.rect, center))) continue;
        walkable[r * cols + c] = true;
      }
    }

    return new WalkableGrid(minX, minY, cols, rows, walkable);
  }

  seedCellsForEntrance(
    entrance: OpeningBlock,
    boundaries: readonly MetricRect[],
  ): Set<number> {
    const rot = normalizeOrthogonalAngle(entrance.rotation);
    const vertical = rot === 90 || rot === 270;
    const candidates = vertical
      ? [
          makeRect(entrance.x, entrance.y, GRID_STEP_METERS, entrance.width),
          makeRect(
            entrance.x - GRID_STEP_METERS,
            entrance.y,
            GRID_STEP_METERS,
            entrance.width,
          ),
        ]
      : [
          makeRect(entrance.x, entrance.y, entrance.width, GRID_STEP_METERS),
          makeRect(
            entrance.x,
            entrance.y - GRID_STEP_METERS,
            entrance.width,
            GRID_STEP_METERS,
          ),
        ];
    const thresholdBands = candidates.filter((band) =>
      boundaries.some((wb) => rectsOverlap(wb, band)),
    );

    const seeds = new Set<number>();
    for (let r = 0; r < this.rows; r++) {
      const top = this.minY + r * GRID_STEP_METERS;
      for (let c = 0; c < this.cols; c++) {
        const idx = r * this.cols + c;
        if (!this.walkable[idx]) continue;
        const cellRect = makeRect(
          this.minX + c * GRID_STEP_METERS,
          top,
          GRID_STEP_METERS,
          GRID_STEP_METERS,
        );
        if (thresholdBands.some((band) => rectsOverlap(cellRect, band))) {
          seeds.add(idx);
        }
      }
    }
    return seeds;
  }

  bfsReachable(seeds: ReadonlySet<number>): Set<number> {
    const visited = new Set<number>();
    const queue: number[] = [];
    for (const seed of seeds) {
      if (this.walkable[seed] && !visited.has(seed)) {
        visited.add(seed);
        queue.push(seed);
      }
    }

    let head = 0;
    while (head < queue.length) {
      const curr = queue[head];
      head++;
      if (curr === undefined) break;

      const r = Math.floor(curr / this.cols);
      const c = curr % this.cols;
      const neighbors = [
        r > 0 ? curr - this.cols : -1,
        r + 1 < this.rows ? curr + this.cols : -1,
        c > 0 ? curr - 1 : -1,
        c + 1 < this.cols ? curr + 1 : -1,
      ];
      for (const nb of neighbors) {
        if (nb >= 0 && this.walkable[nb] && !visited.has(nb)) {
          visited.add(nb);
          queue.push(nb);
        }
      }
    }
    return visited;
  }

  reachableCellsContainingPoint(
    point: MetricPoint,
    reachable: ReadonlySet<number>,
  ): number[] {
    const matches: number[] = [];
    const approxC = Math.floor((point.x - this.minX) / GRID_STEP_METERS);
    const approxR = Math.floor((point.y - this.minY) / GRID_STEP_METERS);

    for (let dr = -1; dr <= 1; dr++) {
      const r = approxR + dr;
      if (r < 0 || r >= this.rows) continue;
      for (let dc = -1; dc <= 1; dc++) {
        const c = approxC + dc;
        if (c < 0 || c >= this.cols) continue;
        const idx = r * this.cols + c;
        if (!reachable.has(idx)) continue;
        const cellRect = makeRect(
          this.minX + c * GRID_STEP_METERS,
          this.minY + r * GRID_STEP_METERS,
          GRID_STEP_METERS,
          GRID_STEP_METERS,
        );
        if (rectContainsPoint(cellRect, point)) {
          matches.push(idx);
        }
      }
    }
    return matches;
  }

  maxDistanceFromSeeds(
    reachable: ReadonlySet<number>,
    seedCells: readonly number[],
  ): { maxMeters: number; farthestPoint: MetricPoint } {
    const distSteps = new Map<number, number>();
    const queue: number[] = [];
    for (const seed of seedCells) {
      if (reachable.has(seed) && !distSteps.has(seed)) {
        distSteps.set(seed, 0);
        queue.push(seed);
      }
    }

    let maxSteps = 0;
    let farthestIdx = seedCells[0] ?? 0;
    let head = 0;

    while (head < queue.length) {
      const curr = queue[head];
      head++;
      if (curr === undefined) break;

      const currDist = distSteps.get(curr) ?? 0;
      const nextDist = currDist + 1;
      const r = Math.floor(curr / this.cols);
      const c = curr % this.cols;
      const neighbors = [
        r > 0 ? curr - this.cols : -1,
        r + 1 < this.rows ? curr + this.cols : -1,
        c > 0 ? curr - 1 : -1,
        c + 1 < this.cols ? curr + 1 : -1,
      ];
      for (const nb of neighbors) {
        if (nb >= 0 && reachable.has(nb) && !distSteps.has(nb)) {
          distSteps.set(nb, nextDist);
          queue.push(nb);
          if (nextDist > maxSteps) {
            maxSteps = nextDist;
            farthestIdx = nb;
          }
        }
      }
    }

    const fr = Math.floor(farthestIdx / this.cols);
    const fc = farthestIdx % this.cols;
    return {
      maxMeters: maxSteps * GRID_STEP_METERS,
      farthestPoint: {
        x: this.minX + (fc + 0.5) * GRID_STEP_METERS,
        y: this.minY + (fr + 0.5) * GRID_STEP_METERS,
      },
    };
  }
}

export function validatePlantaDocument(document: PlantaDocument): ValidationReport {
  const errors: ValidationIssue[] = [];
  const warnings: ValidationIssue[] = [];

  const snappedDoc = snapPlantaDocument(document);
  const boundaries = snappedDoc.blocks.filter(
    (b): b is WalkableBoundaryBlock => b.type === "walkable_boundary",
  );
  const openings = snappedDoc.blocks.filter(
    (b): b is OpeningBlock => b.type === "opening",
  );
  const anchors = snappedDoc.blocks.filter(
    (b): b is AnchorBlock => b.type === "anchor",
  );

  const boundaryRects = boundaries.map(footprintOf);
  const obstacles: ObstacleBox[] = snappedDoc.blocks
    .filter(
      (b): b is GondolaRunBlock | FixtureBlock =>
        b.type === "gondola_run" || b.type === "fixture_block",
    )
    .map((b) => ({ id: b.id, rect: footprintOf(b) }));

  if (boundaries.length === 0) {
    errors.push({
      severity: "error",
      code: "missingWalkableBoundary",
      message: "Defina ao menos um perimetro caminhavel (walkable_boundary).",
      block_ids: [],
    });
  }

  if (boundaryRects.length > 0) {
    for (const obs of obstacles) {
      if (!isContainedInBoundaries(obs.rect, boundaryRects)) {
        errors.push({
          severity: "error",
          code: "obstacleOutsideBoundary",
          message: `Obstaculo ${obs.id} excede os limites da area caminhavel.`,
          block_ids: [obs.id],
          focus_point: {
            x: obs.rect.x + obs.rect.width / 2,
            y: obs.rect.y + obs.rect.height / 2,
          },
        });
      }
    }
  }

  for (let i = 0; i < obstacles.length; i++) {
    const a = obstacles[i];
    if (!a) continue;
    for (let j = i + 1; j < obstacles.length; j++) {
      const b = obstacles[j];
      if (!b) continue;
      const midpoint = {
        x: (a.rect.left + a.rect.right + b.rect.left + b.rect.right) / 4,
        y: (a.rect.top + a.rect.bottom + b.rect.top + b.rect.bottom) / 4,
      };
      if (rectsOverlap(a.rect, b.rect)) {
        errors.push({
          severity: "error",
          code: "obstacleOverlap",
          message: `Sobreposicao detectada entre ${a.id} e ${b.id}.`,
          block_ids: [a.id, b.id],
          focus_point: midpoint,
        });
        continue;
      }

      const gap = corridorGapBetween(a.rect, b.rect);
      if (gap !== null && gap > EPS) {
        recordClearanceIssue(gap, [a.id, b.id], midpoint, errors, warnings);
      }
    }
  }

  if (boundaryRects.length > 0) {
    for (const obs of obstacles) {
      if (!isContainedInBoundaries(obs.rect, boundaryRects)) continue;
      const wallGap = wallClearanceForObstacle(obs.rect, boundaryRects);
      if (wallGap !== null && wallGap > EPS) {
        recordClearanceIssue(
          wallGap,
          [obs.id],
          {
            x: obs.rect.x + obs.rect.width / 2,
            y: obs.rect.y + obs.rect.height / 2,
          },
          errors,
          warnings,
        );
      }
    }
  }

  const activeAnchors = anchors.filter((a) => a.ativa);
  if (activeAnchors.length === 0) {
    errors.push({
      severity: "error",
      code: "zeroActiveAnchors",
      message: "Cadastre ao menos uma Ancora ativa para publicar a Planta.",
      block_ids: [],
    });
  }

  const mainEntrances = openings.filter((o) => o.kind === "entrada_principal");
  if (mainEntrances.length === 0) {
    errors.push({
      severity: "error",
      code: "missingMainEntrance",
      message: "Defina uma abertura de entrada principal (opening).",
      block_ids: [],
    });
    return { can_publish: errors.length === 0, errors, warnings };
  }

  if (boundaryRects.length === 0) {
    return { can_publish: errors.length === 0, errors, warnings };
  }

  const grid = WalkableGrid.build(boundaryRects, obstacles);
  const bfsSeeds = new Set<number>();

  for (const entrance of mainEntrances) {
    const strips = entranceInteriorStrips(entrance, boundaryRects);
    let blocked = strips.length === 0;
    if (!blocked) {
      blocked = strips.some((strip) =>
        obstacles.some((obs) => rectsOverlap(obs.rect, strip)),
      );
    }

    const entranceCells = grid.seedCellsForEntrance(entrance, boundaryRects);
    if (entranceCells.size === 0) {
      blocked = true;
    }

    if (blocked) {
      errors.push({
        severity: "error",
        code: "entranceBlocked",
        message: `Entrada principal ${entrance.id} esta bloqueada.`,
        block_ids: [entrance.id],
        focus_point: { x: entrance.x, y: entrance.y },
      });
    } else {
      for (const cell of entranceCells) {
        bfsSeeds.add(cell);
      }
    }
  }

  const reachableCells = grid.bfsReachable(bfsSeeds);
  const posicoes = generatePosicoes(snappedDoc);

  for (const pos of posicoes) {
    if (grid.reachableCellsContainingPoint(pos.parada, reachableCells).length === 0) {
      errors.push({
        severity: "error",
        code: "unreachablePosicao",
        message: `Posicao ${pos.codigo} sem acesso caminhavel a partir da entrada principal.`,
        block_ids: [pos.gondola_id],
        focus_point: pos.parada,
      });
    }
  }

  const reachableAnchorSeeds: number[] = [];
  for (const anchor of activeAnchors) {
    const matching = grid.reachableCellsContainingPoint(
      { x: anchor.x, y: anchor.y },
      reachableCells,
    );
    if (matching.length === 0) {
      errors.push({
        severity: "error",
        code: "unreachableAnchor",
        message: `Ancora ${anchor.codigo} inacessivel a partir da entrada principal.`,
        block_ids: [anchor.id],
        focus_point: { x: anchor.x, y: anchor.y },
      });
    } else {
      reachableAnchorSeeds.push(...matching);
    }
  }

  if (reachableAnchorSeeds.length > 0) {
    const stretch = grid.maxDistanceFromSeeds(reachableCells, reachableAnchorSeeds);
    if (stretch.maxMeters > MAX_ANCHOR_STRETCH_METERS + EPS) {
      warnings.push({
        severity: "warning",
        code: "longStretchWithoutAnchor",
        message: `Trecho de ${stretch.maxMeters.toFixed(2)} m sem cobertura de Ancora (limite recomendado: 15,00 m).`,
        block_ids: [],
        focus_point: stretch.farthestPoint,
        measured_meters: stretch.maxMeters,
      });
    }
  }

  return {
    can_publish: errors.length === 0,
    errors,
    warnings,
  };
}
