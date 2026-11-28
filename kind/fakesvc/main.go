// A small HTTP service that fails or slows down on purpose, so the SLOs have
// something to measure. FAIL and SLOW are fractions of requests (0.05 = every 20th).
package main

import (
	"log"
	"net/http"
	"os"
	"strconv"
	"sync"
	"time"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promauto"
	"github.com/prometheus/client_golang/prometheus/promhttp"
)

// Deterministic instead of random, so the demo gives the same numbers every run.
type every struct {
	mu   sync.Mutex
	rate float64
	acc  float64
}

func (e *every) next() bool {
	e.mu.Lock()
	defer e.mu.Unlock()
	e.acc += e.rate
	if e.acc >= 1 {
		e.acc--
		return true
	}
	return false
}

func env(name string) float64 {
	v, _ := strconv.ParseFloat(os.Getenv(name), 64)
	return v
}

func main() {
	duration := promauto.NewHistogramVec(prometheus.HistogramOpts{
		Name:        "http_server_request_duration_seconds",
		Help:        "Duration of HTTP requests.",
		ConstLabels: prometheus.Labels{"service_name": os.Getenv("SERVICE_NAME")},
		Buckets:     prometheus.DefBuckets,
	}, []string{"http_route", "http_response_status_code"})

	// Start both series at 0. A series that first shows up at 1 has no earlier
	// sample, so rate() never sees that first failed request.
	duration.WithLabelValues("/api", "200")
	duration.WithLabelValues("/api", "500")

	fail := &every{rate: env("FAIL")}
	slow := &every{rate: env("SLOW")}

	http.HandleFunc("/api", func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		code := http.StatusOK
		if slow.next() {
			time.Sleep(1200 * time.Millisecond)
		}
		if fail.next() {
			code = http.StatusInternalServerError
		}
		w.WriteHeader(code)
		duration.WithLabelValues("/api", strconv.Itoa(code)).Observe(time.Since(start).Seconds())
	})
	http.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		duration.WithLabelValues("/healthz", "200").Observe(0)
	})
	http.Handle("/metrics", promhttp.Handler())
	log.Fatal(http.ListenAndServe(":8080", nil))
}
