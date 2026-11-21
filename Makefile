# Sprechzeit — live AI speaking practice (Go backend + Vite frontend, one binary).
#
#   make dev     Go server (:8081) + Vite dev server (:5173) with hot reload
#   make build   frontend → back/web/dist, then the Go binary back/sprechzeit(.exe)
#   make run     build and run on $PORT (default 8081)
#   make test    go vet, go test, TypeScript check
#   make e2e     browser end-to-end test with a fake microphone (server must be running)
#   make assets  generate missing voice previews and greetings, then exit
#   make tunnel  expose port 8081 publicly with GoPort

ifeq ($(OS),Windows_NT)
  BIN := sprechzeit.exe
else
  BIN := sprechzeit
endif

.PHONY: dev build build-web build-go run test e2e assets tunnel clean

dev: front/node_modules
	cd front && npm run dev

front/node_modules: front/package.json
	cd front && npm ci

build: build-web build-go

build-web: front/node_modules
	cd front && npm run build

build-go:
	cd back && go build -trimpath -ldflags "-s -w" -o $(BIN) .

run: build
	cd back && ./$(BIN)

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
