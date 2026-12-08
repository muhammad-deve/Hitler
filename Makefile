# Sprechzeit — live AI speaking practice (Go backend + Vite frontend, one binary).
#
#   make run     backend (:8080) + frontend dev server (:8081): open http://localhost:8081
#   make dev     same as make run
#   make build   frontend → back/web/dist, then the Go binary back/sprechzeit(.exe)
#   make serve   build and run the single binary (page + API) on :8081
#   make test    go vet, go test, TypeScript check
#   make e2e     browser end-to-end test with a fake microphone (server must be running)
#   make assets  generate missing voice previews and greetings, then exit
#   make tunnel  expose port 8081 publicly with GoPort
#
# Inside back/ or front/, `make run` starts just that half.

ifeq ($(OS),Windows_NT)
  BIN := sprechzeit.exe
else
  BIN := sprechzeit
endif

.PHONY: dev build build-web build-go run serve test e2e assets tunnel clean

run dev: front/node_modules
	cd front && npm run dev

front/node_modules: front/package.json
	cd front && npm ci

build: build-web build-go

build-web: front/node_modules
	cd front && npm run build

build-go:
	cd back && go build -trimpath -ldflags "-s -w" -o $(BIN) .

serve: build
	cd back && PORT=8081 ./$(BIN)

test: front/node_modules
	cd back && go vet ./... && go test ./...
	cd front && npm run typecheck

e2e: front/node_modules
	cd front && npm run test:e2e

assets:
	cd back && go run . --assets-only

tunnel:
	goport http 8081

clean:
	rm -rf back/web/dist/assets back/web/dist/index.html back/$(BIN)
