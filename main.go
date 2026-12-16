package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"mime"
	"net/http"
	"os"
	"os/signal"
	"sync/atomic"
	"syscall"
	"time"
)

var revision = "dev"

func respond(w http.ResponseWriter, status int, body any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(body)
}

func simulate(w http.ResponseWriter, r *http.Request) {
	media, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if media != "application/json" {
		respond(w, 415, map[string]string{"error": "send application/json"})
		return
	}
	var req struct {
		Amount   int64  `json:"amount_minor"`
		Currency string `json:"currency"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	dec.DisallowUnknownFields()
	err := dec.Decode(&req)
	if err == nil && dec.Decode(new(any)) != io.EOF {
		err = errors.New("expected a single JSON object")
	}
	if err != nil {
		respond(w, 400, map[string]string{"error": "expected a single payment simulation with amount_minor and currency"})
		return
	}
	if req.Amount <= 0 || req.Amount > 100000000 || (req.Currency != "GBP" && req.Currency != "EUR" && req.Currency != "USD") {
		respond(w, 422, map[string]string{"error": "supply 1 to 100000000 minor units in GBP, EUR or USD"})
		return
	}
	respond(w, 200, map[string]any{"status": "simulated", "amount_minor": req.Amount, "currency": req.Currency})
}

func handler(ready *atomic.Bool) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		respond(w, 200, map[string]string{"service": "payments-service", "revision": revision, "mode": "simulation"})
	})
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		respond(w, 200, map[string]bool{"alive": true})
	})
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, r *http.Request) {
		ok := ready.Load()
		status := http.StatusOK
		if !ok {
			status = http.StatusServiceUnavailable
		}
		respond(w, status, map[string]bool{"ready": ok})
	})
	mux.HandleFunc("POST /v1/payments/simulate", simulate)
	return mux
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	var ready atomic.Bool
	server := &http.Server{Addr: ":8080", Handler: handler(&ready), ReadHeaderTimeout: 3 * time.Second, ReadTimeout: 5 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 16384}
	done := make(chan error, 1)
	ready.Store(true)
	go func() { done <- server.ListenAndServe() }()
	slog.Info("serving payment simulations", "revision", revision, "addr", server.Addr)
	select {
	case err := <-done:
		slog.Error("server stopped", "error", err)
		os.Exit(1)
	case <-ctx.Done():
		ready.Store(false)
		drain, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := server.Shutdown(drain); err != nil {
			slog.Error("drain failed", "error", err)
			os.Exit(1)
		}
	}
}
