.PHONY: run test image

run:
	go run .

test:
	test -z "$$(gofmt -l *.go)"
	go vet ./...
	go test -race -cover ./...
	bash scripts/test-render.sh

image:
	docker build --build-arg REVISION=$$(git rev-parse HEAD) -t payments:dev .
