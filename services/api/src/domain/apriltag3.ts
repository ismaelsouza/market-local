export type AprilTagFamilyName = "tagStandard41h12" | "tag36h11";

type AprilTagDefinition = {
  readonly totalWidth: number;
  readonly widthAtBorder: number;
  readonly reversedBorder: boolean;
  readonly bitX: readonly number[];
  readonly bitY: readonly number[];
  readonly codeData: readonly bigint[];
};

const TAG_36H11_DEFINITION: AprilTagDefinition = {
  totalWidth: 10,
  widthAtBorder: 8,
  reversedBorder: false,
  bitX: [
    1, 2, 3, 4, 5, 2, 3, 4, 3, 6, 6, 6, 6, 6, 5, 5, 5, 4,
    6, 5, 4, 3, 2, 5, 4, 3, 4, 1, 1, 1, 1, 1, 2, 2, 2, 3,
  ],
  bitY: [
    1, 1, 1, 1, 1, 2, 2, 2, 3, 1, 2, 3, 4, 5, 2, 3, 4, 3,
    6, 6, 6, 6, 6, 5, 5, 5, 4, 6, 5, 4, 3, 2, 5, 4, 3, 4,
  ],
  codeData: [
    0x0000000d7e00984bn, 0x0000000dda664ca7n, 0x0000000dc4a1c821n, 0x0000000e17b470e9n,
    0x0000000ef91d01b1n, 0x0000000f429cdd73n, 0x000000005da29225n, 0x00000001106cba43n,
    0x0000000223bed79dn, 0x000000021f51213cn, 0x000000033eb19ca6n, 0x00000003f76eb0f8n,
    0x0000000469a97414n, 0x000000045dcfe0b0n, 0x00000004a6465f72n, 0x000000051801db96n,
    0x00000005eb946b4en, 0x000000068a7cc2ecn, 0x00000006f0ba2652n, 0x000000078765559dn,
    0x000000087b83d129n, 0x000000086cc4a5c5n, 0x00000008b64df90fn, 0x00000009c577b611n,
    0x0000000a3810f2f5n, 0x0000000af4d75b83n, 0x0000000b59a03fefn, 0x0000000bb1096f85n,
    0x0000000d1b92fc76n, 0x0000000d0dd509d2n, 0x0000000e2cfda160n, 0x00000002ff497c63n,
    0x000000047240671bn, 0x00000005047a2e55n, 0x0000000635ca87c7n, 0x0000000691254166n,
    0x000000068f43d94an, 0x00000006ef24bdb6n, 0x00000008cdd8f886n, 0x00000009de96b718n,
    0x0000000aff6e5a8an, 0x0000000bae46f029n, 0x0000000d225b6d59n, 0x0000000df8ba8c01n,
    0x0000000e3744a22fn, 0x0000000fbb59375dn, 0x000000018a916828n, 0x000000022f29c1ban,
    0x0000000286887d58n, 0x000000041392322en, 0x000000075d18ecd1n, 0x000000087c302743n,
    0x00000008c6317ba9n, 0x00000009e40f36d7n, 0x0000000c0e5a806an, 0x0000000cc78cb87cn,
    0x000000012d2f2d01n, 0x0000000379f36a21n, 0x00000006973f59acn, 0x00000007789ea9f4n,
    0x00000008f1c73e84n, 0x00000008dd287a20n, 0x000000094a4eee4cn, 0x0000000a455379b5n,
  ],
};

const TAG_STANDARD_41H12_DEFINITION: AprilTagDefinition = {
  totalWidth: 9,
  widthAtBorder: 5,
  reversedBorder: true,
  bitX: [
    -2, -1, 0, 1, 2, 3, 4, 5, 1, 2,
    6, 6, 6, 6, 6, 6, 6, 6, 3, 3,
    6, 5, 4, 3, 2, 1, 0, -1, 3, 2,
    -2, -2, -2, -2, -2, -2, -2, -2, 1, 1,
    2,
  ],
  bitY: [
    -2, -2, -2, -2, -2, -2, -2, -2, 1, 1,
    -2, -1, 0, 1, 2, 3, 4, 5, 1, 2,
    6, 6, 6, 6, 6, 6, 6, 6, 3, 3,
    6, 5, 4, 3, 2, 1, 0, -1, 3, 2,
    2,
  ],
  codeData: [
    0x000001bd8a64ad10n, 0x000001bdc4f3b2d5n, 0x000001bdff82b89an, 0x000001be3a11be5fn,
    0x000001be74a0c424n, 0x000001beaf2fc9e9n, 0x000001bee9becfaen, 0x000001bf244dd573n,
    0x000001bf5edcdb38n, 0x000001bf996be0fdn, 0x000001bfd3fae6c2n, 0x000001c00e89ec87n,
    0x000001c04918f24cn, 0x000001c0be36fdd6n, 0x000001c0f8c6039bn, 0x000001c133550960n,
    0x000001c16de40f25n, 0x000001c21d912074n, 0x000001c258202639n, 0x000001c292af2bfen,
    0x000001c307cd3788n, 0x000001c37ceb4312n, 0x000001c3b77a48d7n, 0x000001c3f2094e9cn,
    0x000001c42c985461n, 0x000001c4a1b65febn, 0x000001c4dc4565b0n, 0x000001c516d46b75n,
    0x000001c55163713an, 0x000001c63b9f884en, 0x000001c6762e8e13n, 0x000001c6eb4c999dn,
    0x000001c725db9f62n, 0x000001c7606aa527n, 0x000001c7d588b0b1n, 0x000001c81017b676n,
    0x000001c84aa6bc3bn, 0x000001c88535c200n, 0x000001c8bfc4c7c5n, 0x000001c96f71d914n,
    0x000001c9e48fe49en, 0x000001ca1f1eea63n, 0x000001ca59adf028n, 0x000001cb095b0177n,
    0x000001cb43ea073cn, 0x000001cbb90812c6n, 0x000001cc68b52415n, 0x000001cca34429dan,
    0x000001ccddd32f9fn, 0x000001cd18623564n, 0x000001cd8d8040een, 0x000001cdc80f46b3n,
    0x000001ce029e4c78n, 0x000001ce77bc5802n, 0x000001ceb24b5dc7n, 0x000001ceecda638cn,
    0x000001cf27696951n, 0x000001cf9c8774dbn, 0x000001d086c38befn, 0x000001d136709d3en,
    0x000001d1ab8ea8c8n, 0x000001d25b3bba17n, 0x000001d295cabfdcn, 0x000001d30ae8cb66n,
  ],
};

function getTagDefinition(family: AprilTagFamilyName): AprilTagDefinition {
  return family === "tag36h11"
    ? TAG_36H11_DEFINITION
    : TAG_STANDARD_41H12_DEFINITION;
}

/**
 * Renderiza a matriz booleana (`true` = celula preta) da tag AprilTag 3,
 * preservando a borda branca externa obrigatoria de 1 celula.
 */
export function renderAprilTagMatrix(
  family: AprilTagFamilyName,
  tagId: number,
): boolean[][] {
  const def = getTagDefinition(family);
  if (!Number.isInteger(tagId) || tagId < 0 || tagId >= def.codeData.length) {
    throw new RangeError(
      `tag_id fora do intervalo suportado (0..${def.codeData.length - 1}): ${tagId}`,
    );
  }

  const code = def.codeData[tagId] ?? 0n;
  const total = def.totalWidth;
  const shift = Math.floor((total - def.widthAtBorder) / 2);
  const core: boolean[][] = Array.from({ length: total }, () =>
    Array.from({ length: total }, () => false),
  );

  // Anel da borda estrutural (preto no 36h11; anel branco externo ao anel preto no 41h12).
  for (let y = 0; y < def.widthAtBorder; y++) {
    for (let x = 0; x < def.widthAtBorder; x++) {
      const isBorderEdge =
        x === 0 ||
        x === def.widthAtBorder - 1 ||
        y === 0 ||
        y === def.widthAtBorder - 1;
      const row = core[y + shift];
      if (row && isBorderEdge) {
        row[x + shift] = true;
      }
    }
  }

  if (def.reversedBorder) {
    // No formato Standard41h12, a borda externa a box 5x5 (shift-1 .. total-shift) e branca (false).
    const minW = shift - 1;
    const maxW = total - shift;
    for (let y = minW; y <= maxW; y++) {
      for (let x = minW; x <= maxW; x++) {
        if (x === minW || x === maxW || y === minW || y === maxW) {
          const row = core[y];
          if (row) row[x] = false;
        }
      }
    }
  }

  const nbits = def.bitX.length;
  for (let i = 0; i < nbits; i++) {
    const bitIsWhite = ((code >> BigInt(nbits - 1 - i)) & 1n) === 1n;
    const bx = (def.bitX[i] ?? 0) + shift;
    const by = (def.bitY[i] ?? 0) + shift;
    const row = core[by];
    if (row && bx >= 0 && bx < total) {
      row[bx] = !bitIsWhite;
    }
  }

  // Envolve com zona silenciosa branca externa obrigatoria (para tagStandard41h12 cujos bits chegam a borda).
  if (def.reversedBorder) {
    const paddedSize = total + 2;
    const padded: boolean[][] = Array.from({ length: paddedSize }, () =>
      Array.from({ length: paddedSize }, () => false),
    );
    for (let y = 0; y < total; y++) {
      const srcRow = core[y];
      const dstRow = padded[y + 1];
      if (!srcRow || !dstRow) continue;
      for (let x = 0; x < total; x++) {
        dstRow[x + 1] = srcRow[x] ?? false;
      }
    }
    return padded;
  }

  return core;
}
