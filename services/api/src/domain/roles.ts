export const ADMIN_ROLES = {
  ADMIN_PLATAFORMA: "admin_plataforma",
  ADMIN_REDE: "admin_rede",
  OPERADOR_LOJA: "operador_loja",
} as const;

export type AdminRole = (typeof ADMIN_ROLES)[keyof typeof ADMIN_ROLES];

export type AuthenticatedPrincipal = {
  id: string;
  email: string;
  role: AdminRole;
  rede_id: string | null;
  loja_ids: string[];
};
