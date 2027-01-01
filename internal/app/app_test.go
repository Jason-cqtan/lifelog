package app

import (
	"io"
	"log"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/Jason-cqtan/lifelog/internal/export"
	"github.com/Jason-cqtan/lifelog/internal/model"
	"github.com/Jason-cqtan/lifelog/internal/polyline"
	"github.com/Jason-cqtan/lifelog/internal/store"
)

// Caddy prefers a precompressed copy over the file itself, so one left from an
// earlier export would hide every route added since.
func TestExportSiteDropsStaleCompressedRoutes(t *testing.T) {
	const answer = "test"
	t.Setenv("LIFELOG_MAP_ANSWER", answer)
	st, err := store.Open(t.TempDir(), answer)
	if err != nil {
		t.Fatal(err)
	}
	run := model.Activity{
		Source: "garmin", SourceID: "1", Type: model.Run, Distance: 5000,
		StartTime: time.Date(2027, 1, 1, 0, 55, 0, 0, time.UTC),
		Polyline:  polyline.Encode([][2]float64{{29.50, 106.50}, {29.52, 106.53}}),
	}
	st.UpsertActivity(run)

	www := t.TempDir()
	routes := filepath.Join(www, export.RoutesFile)
	for _, ext := range []string{"", ".br", ".zst", ".gz"} {
		if err := os.WriteFile(routes+ext, []byte("stale"), 0o644); err != nil {
			t.Fatal(err)
		}
	}

	if err := ExportSite(st, www, "", log.New(io.Discard, "", 0)); err != nil {
		t.Fatal(err)
	}

	for _, ext := range []string{".br", ".zst", ".gz"} {
		if _, err := os.Stat(routes + ext); !os.IsNotExist(err) {
			t.Errorf("stale %s%s still there (err %v)", export.RoutesFile, ext, err)
		}
	}
	blob, err := os.ReadFile(routes)
	if err != nil {
		t.Fatal(err)
	}
	opened, err := export.OpenRoutes(blob, answer)
	if err != nil {
		t.Fatal(err)
	}
	if opened[run.Key()] == "" {
		t.Errorf("%s lacks the new route", export.RoutesFile)
	}
}
