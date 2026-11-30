import type { SqlExecutor } from "./database.js";

const SCHEMA_SQL = `
CREATE TABLE IF NOT EXISTS redes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  nome TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS lojas (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  rede_id UUID NOT NULL REFERENCES redes(id) ON DELETE CASCADE,
  codigo TEXT NOT NULL,
  nome TEXT NOT NULL,
  latitude DOUBLE PRECISION NULL,
  longitude DOUBLE PRECISION NULL,
  versao_catalogo INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (rede_id, codigo),
  CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CHECK (latitude IS NULL OR (latitude >= -90 AND latitude <= 90)),
  CHECK (longitude IS NULL OR (longitude >= -180 AND longitude <= 180))
);

ALTER TABLE lojas
  ADD COLUMN IF NOT EXISTS versao_catalogo INTEGER NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS admin_accounts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('admin_plataforma', 'admin_rede', 'operador_loja')),
  rede_id UUID NULL REFERENCES redes(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (
    (role = 'admin_plataforma' AND rede_id IS NULL) OR
    (role <> 'admin_plataforma' AND rede_id IS NOT NULL)
  )
);

CREATE TABLE IF NOT EXISTS operador_lojas (
  account_id UUID NOT NULL REFERENCES admin_accounts(id) ON DELETE CASCADE,
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  PRIMARY KEY (account_id, loja_id)
);

CREATE TABLE IF NOT EXISTS refresh_tokens (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id UUID NOT NULL REFERENCES admin_accounts(id) ON DELETE CASCADE,
  token_hash TEXT NOT NULL UNIQUE,
  family_id UUID NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ NULL,
  replaced_by_id UUID NULL REFERENCES refresh_tokens(id),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS plantas (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  nome TEXT NOT NULL DEFAULT 'Planta Principal',
  andar INTEGER NOT NULL DEFAULT 0,
  ordem INTEGER NOT NULL DEFAULT 0,
  ativa BOOLEAN NOT NULL DEFAULT TRUE,
  versao_planta INTEGER NOT NULL DEFAULT 0,
  georref_lat DOUBLE PRECISION NULL,
  georref_lon DOUBLE PRECISION NULL,
  georref_azimute DOUBLE PRECISION NULL,
  referencia_fundo JSONB NULL,
  rascunho JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (loja_id, ordem),
  CHECK ((georref_lat IS NULL) = (georref_lon IS NULL) AND (georref_lat IS NULL) = (georref_azimute IS NULL)),
  CHECK (georref_lat IS NULL OR (georref_lat >= -90 AND georref_lat <= 90)),
  CHECK (georref_lon IS NULL OR (georref_lon >= -180 AND georref_lon <= 180)),
  CHECK (georref_azimute IS NULL OR (georref_azimute >= 0 AND georref_azimute < 360))
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_plantas_loja_unica_ativa
  ON plantas (loja_id)
  WHERE ativa = TRUE;

CREATE TABLE IF NOT EXISTS planta_versoes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  planta_id UUID NOT NULL REFERENCES plantas(id) ON DELETE CASCADE,
  versao_planta INTEGER NOT NULL,
  snapshot JSONB NOT NULL,
  georref_lat DOUBLE PRECISION NULL,
  georref_lon DOUBLE PRECISION NULL,
  georref_azimute DOUBLE PRECISION NULL,
  publicada_por UUID NULL REFERENCES admin_accounts(id) ON DELETE SET NULL,
  publicada_em TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (planta_id, versao_planta)
);

CREATE TABLE IF NOT EXISTS posicoes (
  id TEXT NOT NULL,
  planta_id UUID NOT NULL REFERENCES plantas(id) ON DELETE CASCADE,
  gondola_id TEXT NOT NULL,
  codigo TEXT NOT NULL,
  corredor TEXT NOT NULL,
  lado TEXT NOT NULL,
  secao_id TEXT NULL,
  x DOUBLE PRECISION NOT NULL,
  y DOUBLE PRECISION NOT NULL,
  parada_x DOUBLE PRECISION NOT NULL,
  parada_y DOUBLE PRECISION NOT NULL,
  PRIMARY KEY (planta_id, id)
);

CREATE TABLE IF NOT EXISTS loja_ancora_codigos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  anchor_block_id TEXT NOT NULL,
  codigo TEXT NOT NULL,
  tag_family TEXT NOT NULL CHECK (tag_family IN ('tagStandard41h12', 'tag36h11')),
  tag_id INTEGER NOT NULL CHECK (tag_id >= 0),
  ativa BOOLEAN NOT NULL DEFAULT TRUE,
  desativada_em TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (loja_id, codigo),
  UNIQUE (loja_id, tag_family, tag_id)
);

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'produtos' AND column_name = 'loja_id'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'produtos' AND column_name = 'rede_id'
  ) THEN
    DROP TABLE IF EXISTS alocacoes CASCADE;
    DROP TABLE IF EXISTS produto_eans CASCADE;
    DROP TABLE IF EXISTS produtos CASCADE;
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS produtos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  rede_id UUID NOT NULL REFERENCES redes(id) ON DELETE CASCADE,
  codigo_interno TEXT NOT NULL,
  nome TEXT NOT NULL,
  marca TEXT NULL,
  categoria TEXT NULL,
  sinonimos TEXT[] NOT NULL DEFAULT '{}',
  foto_storage_key TEXT NULL,
  miniatura_storage_key TEXT NULL,
  foto_url TEXT NULL,
  miniatura_url TEXT NULL,
  disponivel BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (rede_id, codigo_interno)
);

CREATE TABLE IF NOT EXISTS produto_eans (
  produto_id UUID NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  rede_id UUID NOT NULL REFERENCES redes(id) ON DELETE CASCADE,
  ean TEXT NOT NULL,
  PRIMARY KEY (produto_id, ean)
);

CREATE INDEX IF NOT EXISTS idx_produto_eans_rede_ean
  ON produto_eans (rede_id, ean);

CREATE TABLE IF NOT EXISTS alocacoes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  planta_id UUID NOT NULL,
  posicao_id TEXT NOT NULL,
  produto_id UUID NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  tipo TEXT NOT NULL CHECK (tipo IN ('principal', 'secundaria')),
  dica TEXT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (planta_id, posicao_id) REFERENCES posicoes(planta_id, id) ON DELETE CASCADE,
  UNIQUE (produto_id, planta_id, posicao_id)
);

ALTER TABLE alocacoes
  ADD COLUMN IF NOT EXISTS dica TEXT NULL;

ALTER TABLE alocacoes
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT now();

CREATE TABLE IF NOT EXISTS loja_produtos (
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  produto_id UUID NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  disponivel BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (loja_id, produto_id)
);

CREATE TABLE IF NOT EXISTS catalogo_versoes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  versao_catalogo INTEGER NOT NULL,
  snapshot JSONB NOT NULL,
  publicada_por UUID NULL REFERENCES admin_accounts(id) ON DELETE SET NULL,
  publicada_em TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (loja_id, versao_catalogo)
);

CREATE TABLE IF NOT EXISTS outbox_eventos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  rede_id UUID NOT NULL REFERENCES redes(id) ON DELETE CASCADE,
  idempotency_key TEXT NOT NULL UNIQUE,
  tipo TEXT NOT NULL CHECK (tipo IN (
    'avisar_loja_mapear',
    'chegada_confirmada',
    'busca_sem_alocacao',
    'navegacao_iniciada',
    'recalibracao_ou_perda_tracking'
  )),
  produto_id UUID NULL REFERENCES produtos(id) ON DELETE CASCADE,
  termo_busca TEXT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  occurred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_outbox_eventos_loja_tipo_produto
  ON outbox_eventos (loja_id, tipo, produto_id);
`;

export async function runMigrations(executor: SqlExecutor): Promise<void> {
  await executor.query(SCHEMA_SQL);
}
