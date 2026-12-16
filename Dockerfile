FROM --platform=$BUILDPLATFORM golang:1.27.5-bookworm@sha256:d4287285014a0f2664e06158c254c19ac707abbdc2120e66cf6a5b6b6d29ed8f AS build
WORKDIR /src
COPY go.mod main.go ./
ARG TARGETARCH
ARG REVISION=dev
RUN CGO_ENABLED=0 GOOS=linux GOARCH=$TARGETARCH go build -buildvcs=false -trimpath \
    -ldflags="-s -w -X main.revision=${REVISION}" -o /out/payments .

FROM scratch
ARG REVISION=dev
LABEL org.opencontainers.image.source="https://github.com/feminofsky/payments-service" \
      org.opencontainers.image.revision="${REVISION}"
COPY --from=build /out/payments /payments
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/payments"]
