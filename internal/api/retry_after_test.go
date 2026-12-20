package api

import (
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"
)

func TestRetryAfterShrinksAsTimePasses(t *testing.T) {
	now := time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC)
	// 1 token every 10 seconds, burst of 1.
	lim := NewRateLimiter(1, 0.1)
	lim.now = func() time.Time { return now }

	srv := NewServer(slog.New(slog.NewTextHandler(io.Discard, nil)))
	srv.ScanLimiter = lim
	h := srv.Handler()

	doReq := func() *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodGet, "/api/v1/scan?asset=native", nil)
		req.RemoteAddr = "203.0.113.55:12345"
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec
	}

	// Consume the single burst token.
	if rec := doReq(); rec.Code == http.StatusTooManyRequests {
		t.Fatalf("first request unexpectedly rate-limited")
	}

	// Immediate retry: should be 429 with an integer Retry-After.
	rec1 := doReq()
	if rec1.Code != http.StatusTooManyRequests {
		t.Fatalf("second request status = %d, want 429", rec1.Code)
	}
	wait1, err := strconv.Atoi(rec1.Header().Get("Retry-After"))
	if err != nil || wait1 <= 0 {
		t.Fatalf("first Retry-After = %q, want positive integer", rec1.Header().Get("Retry-After"))
	}

	// Advance clock by 6 seconds; the remaining wait must shrink.
	now = now.Add(6 * time.Second)
	rec2 := doReq()
	if rec2.Code != http.StatusTooManyRequests {
		t.Fatalf("third request status = %d, want 429", rec2.Code)
	}
	wait2, err := strconv.Atoi(rec2.Header().Get("Retry-After"))
	if err != nil || wait2 <= 0 {
		t.Fatalf("second Retry-After = %q, want positive integer", rec2.Header().Get("Retry-After"))
	}
	if wait2 >= wait1 {
		t.Fatalf("Retry-After did not shrink as time passed: wait1=%d, wait2=%d", wait1, wait2)
	}
}

func TestSSERateLimitReturnsIntegerRetryAfter(t *testing.T) {
	srv := NewServer(slog.New(slog.NewTextHandler(io.Discard, nil)))
	srv.EventsLimiter = NewEventsLimiter(0)
	h := srv.Handler()

	req := httptest.NewRequest(http.MethodGet, "/api/v1/events?asset=USDC:GA5ZSEJYB37JRC5AVCIA5MOP4RHTM335X2KGX3IHOJAPP5RE34K4KZVN", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)

	if rec.Code != http.StatusTooManyRequests {
		t.Fatalf("SSE over cap status = %d, want 429", rec.Code)
	}
	wait, err := strconv.Atoi(rec.Header().Get("Retry-After"))
	if err != nil || wait <= 0 {
		t.Fatalf("SSE 429 Retry-After = %q, want positive integer", rec.Header().Get("Retry-After"))
	}
}
