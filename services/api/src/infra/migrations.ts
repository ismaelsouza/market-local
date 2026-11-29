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
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (rede_id, codigo),
  CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CHECK (latitude IS NULL OR (latitude >= -90 AND latitude <= 90)),
  CHECK (longitude IS NULL OR (longitude >= -180 AND longitude <= 180))
);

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

CREATE TABLE IF NOT EXISTS produtos (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  loja_id UUID NOT NULL REFERENCES lojas(id) ON DELETE CASCADE,
  codigo_externo TEXT NOT NULL,
  nome TEXT NOT NULL,
  disponivel BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (loja_id, codigo_externo)
);

CREATE TABLE IF NOT EXISTS alocacoes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  planta_id UUID NOT NULL,
  posicao_id TEXT NOT NULL,
  produto_id UUID NOT NULL REFERENCES produtos(id) ON DELETE CASCADE,
  tipo TEXT NOT NULL CHECK (tipo IN ('principal', 'secundaria')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  FOREIGN KEY (planta_id, posicao_id) REFERENCES posicoes(planta_id, id) ON DELETE CASCADE,
  UNIQUE (produto_id, planta_id, posicao_id)
);
`;

export async function runMigrations(executor: SqlExecutor): Promise<void> {
  await executor.query(SCHEMA_SQL);
}
