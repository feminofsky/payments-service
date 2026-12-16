.PHONY: run test image setup-gitops

run:
	go run .

test:
	test -z "$$(gofmt -l *.go)"
	go vet ./...
	go test -race -cover ./...
	bash scripts/test-render.sh
	bash scripts/test-propose.sh

image:
	docker build --build-arg REVISION=$$(git rev-parse HEAD) -t payments:dev .

setup-gitops:
	bash scripts/setup-gitops.sh
