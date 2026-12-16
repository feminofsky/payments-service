package main

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
)

func TestRoutes(t *testing.T) {
	var ready atomic.Bool
	h := handler(&ready)
	for _, tt := range []struct {
		method, path string
		ready        bool
		status       int
		want         string
	}{
		{"GET", "/", true, 200, "payments-service"},
		{"GET", "/healthz", false, 200, `"alive":true`},
		{"GET", "/readyz", false, 503, `"ready":false`},
		{"GET", "/readyz", true, 200, `"ready":true`},
		{"GET", "/unknown", true, 404, ""},
		{"GET", "/v1/payments/simulate", true, 405, ""},
	} {
		ready.Store(tt.ready)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, httptest.NewRequest(tt.method, tt.path, nil))
		if w.Code != tt.status || !strings.Contains(w.Body.String(), tt.want) {
			t.Errorf("%s: %d %s", tt.path, w.Code, w.Body)
		}
	}
}

func TestSimulation(t *testing.T) {
	const good = `{"amount_minor":1250,"currency":"GBP"}`
	for _, tt := range []struct {
		name, body, media string
		status            int
	}{
		{"valid", good, "application/json; charset=utf-8", 200},
		{"wrong media", good, "text/plain", 415},
		{"zero", `{"amount_minor":0,"currency":"GBP"}`, "application/json", 422},
		{"negative", `{"amount_minor":-2,"currency":"GBP"}`, "application/json", 422},
		{"fraction", `{"amount_minor":0.5,"currency":"USD"}`, "application/json", 400},
		{"over limit", `{"amount_minor":100000001,"currency":"USD"}`, "application/json", 422},
		{"unknown currency", `{"amount_minor":3,"currency":"ZZZ"}`, "application/json", 422},
		{"unknown field", `{"amount_minor":3,"currency":"USD","extra":"private-value"}`, "application/json", 400},
		{"two objects", good + good, "application/json", 400},
		{"oversized", strings.Repeat(" ", 1100) + good, "application/json", 400},
		{"malformed", "{", "application/json", 400},
	} {
		t.Run(tt.name, func(t *testing.T) {
			req := httptest.NewRequest("POST", "/v1/payments/simulate", strings.NewReader(tt.body))
			req.Header.Set("Content-Type", tt.media)
			w := httptest.NewRecorder()
			simulate(w, req)
			if w.Code != tt.status || !json.Valid(w.Body.Bytes()) || strings.Contains(w.Body.String(), "private-value") {
				t.Fatalf("%d %s", w.Code, w.Body)
			}
			if w.Code == 200 && strings.TrimSpace(w.Body.String()) != `{"amount_minor":1250,"currency":"GBP","status":"simulated"}` {
				t.Fatal(w.Body)
			}
		})
	}
}
