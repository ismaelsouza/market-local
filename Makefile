.PHONY: infra-up infra-down api-test planta-test native-test app-test app-build-web verify-all

COMPOSE := docker compose -f infra/docker-compose.yml

infra-up:
	$(COMPOSE) up -d postgres minio minio-init

infra-down:
	$(COMPOSE) down

api-test:
	pnpm --dir services/api run typecheck && pnpm --dir services/api run test

planta-test:
	$(COMPOSE) --profile tools run --rm -w /workspace/packages/planta_core flutter sh -c "dart pub get && dart analyze && dart test"

native-test:
	$(MAKE) -C packages/wayfinder_apriltag_core test

app-test:
	$(COMPOSE) --profile tools run --rm -w /workspace/apps/app flutter sh -c "flutter pub get && flutter analyze && flutter test"

app-build-web:
	$(COMPOSE) --profile tools run --rm -w /workspace/apps/app flutter sh -c "flutter build web --wasm"

verify-all: api-test planta-test native-test app-test app-build-web
