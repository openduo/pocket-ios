// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

// mock-channel is a development tool that stands in for the ambient channel's message surface
// (docs/ble-protocol.md §2, §3), so the app's upload, RESULT and reply path can be exercised
// without a real channel. It does no ASR: the "transcript" describes the received packets. A
// message is accepted with 202; its row, `message cleaned` (voice), the turn and the answer
// arrive on /live, the answer after -answer-delay. Rows carry a cursor (`seq`): /live?since=
// replays the rows after it before `ready`, and /api/imlog?since= returns them without a socket.
// POST /api/upload takes a body up to -upload-max and keeps it in memory for GET /api/attachment; a
// message's files come back in a row of DuoDuo's.
//
// Speech: the mock has no synthesis; it speaks with the packets of the last voice message it
// received. It has no capture seat, so every socket opened with `audio=1` is a mouth (message
// mode): each answer is declared with `speech` and its packets follow unpaced, and the row says
// spoken. POST /api/speech returns the same packets in the voice message framing (422
// nothing_to_speak for a blank text, 503 cerebellum_unavailable before any voice message).
//
// Pairing: POST /api/pair accepts any non-empty code and binds the device to -room with a fixed
// token; the mock checks no tokens and has no session viewer.
//
//	go run . -listen <tailnet-ip>:38199 [-answer-delay 3s] [-no-answer] [-upload-max 0] [-room mock]
//
// Then open duoduopocket://pair?host=<that address>&port=38199&tls=0&code=any on the phone.
package main

import (
	"context"
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
)

type entry struct {
	Seq         int64        `json:"seq"`
	At          string       `json:"at"`
	Kind        string       `json:"kind"`
	Speaker     string       `json:"speaker,omitempty"`
	Text        string       `json:"text"`
	UttID       string       `json:"utt_id,omitempty"`
	VoiceSource string       `json:"voice_source,omitempty"`
	MessageIDs  []string     `json:"message_ids,omitempty"`
	Unspoken    bool         `json:"unspoken,omitempty"`
	Attachments []attachment `json:"attachments,omitempty"`
}

type attachment struct {
	Name   string `json:"name"`
	Mime   string `json:"mime"`
	SHA256 string `json:"sha256"`
}

var (
	mu       sync.Mutex
	receipts = map[string][]byte{} // Idempotency-Key -> first 202 body
	files    = map[string][]byte{} // sha256 -> uploaded file
	imlog    []entry
	lastSeq  int64
	sockets  = map[*websocket.Conn]bool{} // value: opened with audio=1 (a mouth)
	voice    [][]byte                     // packets of the last voice message: the mock's "speech"
	delay    = flag.Duration("answer-delay", 3*time.Second, "time from transcript to answer_final")
	noAnswer = flag.Bool("no-answer", false, "end each turn with turn idle and no answer (docs/ble-protocol.md §9)")
	// uploadMax is published as limits.upload_max_bytes; 0 publishes null (uploads off).
	uploadMax = flag.Int("upload-max", 0, "limits.upload_max_bytes in /api/state; 0 means null (uploads and voice off in the app)")
	uuidRE    = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
)

func main() {
	listen := flag.String("listen", "127.0.0.1:38199", "address to listen on")
	room := flag.String("room", "mock", "the room a paired device is bound to")
	flag.Parse()
	http.HandleFunc("/api/pair", func(w http.ResponseWriter, r *http.Request) {
		var body struct {
			Code string `json:"code"`
		}
		if r.Method != http.MethodPost || json.NewDecoder(r.Body).Decode(&body) != nil || body.Code == "" {
			writeJSON(w, 400, map[string]string{"error": "bad_body"})
			return
		}
		writeJSON(w, 200, map[string]any{"device_id": "mock-device", "name": "mock", "room": *room,
			"room_name": *room, "scope": "room", "token": "mock-token"})
	})
	http.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 200, map[string]any{"ok": true, "mock": true})
	})
	http.HandleFunc("/api/messages", message)
	http.HandleFunc("/api/upload", upload)
	http.HandleFunc("/api/attachment", download)
	http.HandleFunc("/api/speech", speech)
	gone := func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, 410, map[string]string{"error": "update_required", "replacement": "/api/messages"})
	}
	http.HandleFunc("/api/voice", gone)
	http.HandleFunc("/api/inject", gone)
	http.HandleFunc("/api/state", func(w http.ResponseWriter, r *http.Request) {
		var limit any
		if *uploadMax > 0 {
			limit = *uploadMax
		}
		writeJSON(w, 200, map[string]any{
			"room": r.URL.Query().Get("room"), "date": time.Now().Format("2006-01-02"),
			"daemon_ok": true, "cerebellum_ok": true, "limits": map[string]any{"upload_max_bytes": limit},
		})
	})
	http.HandleFunc("/api/imlog", func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		mu.Lock()
		defer mu.Unlock()
		if s := q.Get("since"); s != "" {
			since, err := strconv.ParseInt(s, 10, 64)
			if err != nil || q.Get("date") != "" {
				writeJSON(w, 400, map[string]string{"error": "bad_since"})
				return
			}
			writeJSON(w, 200, map[string]any{"room": q.Get("room"), "entries": rowsAfter(since), "seq": lastSeq})
			return
		}
		date := q.Get("date")
		if _, err := time.Parse("2006-01-02", date); err != nil {
			writeJSON(w, 400, map[string]string{"error": "date must be YYYY-MM-DD"})
			return
		}
		rows := []entry{}
		for _, e := range imlog {
			if t, err := time.Parse(time.RFC3339, e.At); err == nil && t.Local().Format("2006-01-02") == date {
				rows = append(rows, e)
			}
		}
		writeJSON(w, 200, map[string]any{"room": q.Get("room"), "date": date, "entries": rows})
	})
	http.HandleFunc("/live", live)
	http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, "<!doctype html><meta charset=utf-8><title>mock channel</title><p>mock channel: room "+r.URL.Query().Get("room")+"</p>")
	})
	log.Printf("mock channel on http://%s", *listen)
	log.Fatal(http.ListenAndServe(*listen, nil))
}

// upload is POST /api/upload: the file's hash, or 413 above -upload-max.
func upload(w http.ResponseWriter, r *http.Request) {
	if *uploadMax == 0 {
		writeJSON(w, 503, map[string]string{"error": "upload_max_bytes is null"})
		return
	}
	if r.ContentLength > int64(*uploadMax) {
		writeJSON(w, 413, map[string]string{"error": "body too large"})
		return
	}
	start := time.Now()
	body, err := io.ReadAll(r.Body)
	if err != nil {
		log.Printf("upload cut after %d bytes: %v", len(body), err)
		return
	}
	sum := sha256.Sum256(body)
	name, sha := r.URL.Query().Get("name"), hex.EncodeToString(sum[:])
	mu.Lock()
	files[sha] = body
	mu.Unlock()
	log.Printf("upload %s bytes=%d sha256=%s in %s", name, len(body), sha, time.Since(start).Round(time.Millisecond))
	writeJSON(w, 200, map[string]string{"name": name, "mime": r.Header.Get("Content-Type"), "sha256": sha, "path": "/mock/" + sha})
}

// download is GET /api/attachment: an uploaded file, whole, as the channel sends it.
func download(w http.ResponseWriter, r *http.Request) {
	mu.Lock()
	body, ok := files[r.URL.Query().Get("sha256")]
	mu.Unlock()
	if !ok {
		writeJSON(w, 404, map[string]string{"error": "attachment not found"})
		return
	}
	log.Printf("download %s bytes=%d", r.URL.Query().Get("name"), len(body))
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Write(body)
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(v)
}

// rowsAfter returns the rows with seq above since; mu is held.
func rowsAfter(since int64) []entry {
	rows := []entry{}
	for _, e := range imlog {
		if e.Seq > since {
			rows = append(rows, e)
		}
	}
	return rows
}

// appendRow stamps the next seq (never below the clock, the channel's rule), logs the row and
// sends it on every socket.
func appendRow(e entry) {
	mu.Lock()
	lastSeq = max(lastSeq+1, time.Now().UnixMilli())
	e.Seq = lastSeq
	e.At = time.Now().UTC().Format(time.RFC3339)
	imlog = append(imlog, e)
	mu.Unlock()
	broadcast(map[string]any{"type": "row", "seq": e.Seq, "row": e})
}

func message(w http.ResponseWriter, r *http.Request) {
	key := strings.ToLower(r.Header.Get("Idempotency-Key"))
	if r.Method != "POST" {
		writeJSON(w, 405, map[string]string{"error": "method_not_allowed"})
		return
	}
	if !uuidRE.MatchString(key) {
		writeJSON(w, 400, map[string]string{"error": "idempotency_key_required"})
		return
	}
	mu.Lock()
	if prev, ok := receipts[key]; ok {
		mu.Unlock()
		log.Printf("message %s repeated: returning first receipt", key)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(202)
		w.Write(prev)
		return
	}
	mu.Unlock()
	body, _ := io.ReadAll(r.Body)
	switch r.Header.Get("Content-Type") {
	case "application/json":
		var m struct {
			Text        string       `json:"text"`
			Attachments []attachment `json:"attachments"`
		}
		if json.Unmarshal(body, &m) != nil || strings.TrimSpace(m.Text) == "" && len(m.Attachments) == 0 {
			writeJSON(w, 400, map[string]string{"message_id": key, "error": "bad_body"})
			return
		}
		accept(w, key)
		go func() {
			appendRow(entry{Kind: "typed", Text: m.Text, UttID: key, Attachments: m.Attachments})
			answer(key, "收到："+m.Text)
			if len(m.Attachments) > 0 { // the files come back, as files DuoDuo sends: a row after the answer
				appendRow(entry{Kind: "answer", Speaker: "多多", Attachments: m.Attachments})
			}
		}()
	case "application/vnd.ambient.opus-packets":
		src := r.Header.Get("X-Voice-Source")
		n, bytes, ok := packets(body)
		if !ok || n == 0 || (src != "passport" && src != "phone") {
			writeJSON(w, 400, map[string]string{"message_id": key, "error": "bad_body"})
			return
		}
		accept(w, key)
		mu.Lock()
		voice = split(body)
		mu.Unlock()
		log.Printf("voice %s source=%s packets=%d bytes=%d", key, src, n, bytes)
		text := fmt.Sprintf("(mock %s) %d packets, %.1f s", src, n, float64(n)*0.02)
		go func() {
			// The row carries the text the brain receives; then the cleaned event.
			appendRow(entry{Kind: "typed", Text: text, UttID: key, VoiceSource: src})
			broadcast(map[string]any{"type": "message", "id": key, "state": "cleaned", "text": text})
			answer(key, "收到："+text)
		}()
	default:
		writeJSON(w, 415, map[string]string{"message_id": key, "error": "unsupported_media_type"})
	}
}

func accept(w http.ResponseWriter, key string) {
	res, _ := json.Marshal(map[string]string{"message_id": key, "at": time.Now().UTC().Format(time.RFC3339)})
	mu.Lock()
	receipts[key] = res
	mu.Unlock()
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(202)
	w.Write(res)
}

// packets counts `[u16 LE length][opus packet]` frames; ok is false on a truncated body.
func packets(body []byte) (n, bytes int, ok bool) {
	for off := 0; off < len(body); {
		if off+2 > len(body) {
			return n, bytes, false
		}
		l := int(binary.LittleEndian.Uint16(body[off:]))
		off += 2 + l
		if off > len(body) {
			return n, bytes, false
		}
		n++
		bytes += l
	}
	return n, bytes, true
}

// split returns the packets of a well-formed `[u16 LE length][opus packet]` body.
func split(body []byte) [][]byte {
	var out [][]byte
	for off := 0; off+2 <= len(body); {
		l := int(binary.LittleEndian.Uint16(body[off:]))
		if off+2+l > len(body) {
			break
		}
		out = append(out, body[off+2:off+2+l])
		off += 2 + l
	}
	return out
}

// frame encodes packets in the voice message framing.
func frame(packets [][]byte) []byte {
	var out []byte
	for _, p := range packets {
		out = binary.LittleEndian.AppendUint16(out, uint16(len(p)))
		out = append(out, p...)
	}
	return out
}

// speech is POST /api/speech: a read aloud, answered with the last voice message's packets.
func speech(w http.ResponseWriter, r *http.Request) {
	if r.Method != "POST" {
		writeJSON(w, 405, map[string]string{"error": "method_not_allowed"})
		return
	}
	if r.Header.Get("Content-Type") != "application/json" {
		writeJSON(w, 415, map[string]string{"error": "unsupported_media_type"})
		return
	}
	var m struct {
		Text *string `json:"text"`
	}
	if b, _ := io.ReadAll(r.Body); json.Unmarshal(b, &m) != nil || m.Text == nil {
		writeJSON(w, 400, map[string]string{"error": "bad_body"})
		return
	}
	if strings.TrimSpace(*m.Text) == "" {
		writeJSON(w, 422, map[string]string{"error": "nothing_to_speak"})
		return
	}
	mu.Lock()
	packets := voice
	mu.Unlock()
	if len(packets) == 0 {
		writeJSON(w, 503, map[string]string{"error": "cerebellum_unavailable"})
		return
	}
	w.Header().Set("Content-Type", "application/vnd.ambient.opus-packets")
	w.WriteHeader(200)
	w.Write(frame(packets))
	log.Printf("read aloud: %d packets", len(packets))
}

// speak declares the speech to every mouth and writes its packets unpaced. Returns whether any
// mouth received it.
func speak(id string) bool {
	mu.Lock()
	defer mu.Unlock()
	if len(voice) == 0 {
		return false
	}
	spoke := false
	for c, mouth := range sockets {
		if !mouth {
			continue
		}
		send(c, map[string]any{"type": "speech", "speech_id": id})
		for _, p := range voice {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			c.Write(ctx, websocket.MessageBinary, p)
			cancel()
		}
		spoke = true
	}
	return spoke
}

// answer plays one brain turn for the message: received, thinking, a tool call, a partial
// answer, the answer and its row, then turn idle (docs/ble-protocol.md §9).
func answer(id, text string) {
	ids := []string{id}
	speech := "c-" + id
	turn := func(phase string) { broadcast(map[string]any{"type": "turn", "message_ids": ids, "phase": phase}) }
	turn("received")
	turn("thinking")
	time.Sleep(*delay / 4)
	turn("tool")
	time.Sleep(*delay / 4)
	if *noAnswer {
		time.Sleep(*delay / 2)
		turn("idle")
		log.Printf("turn idle without answer %s", id)
		return
	}
	time.Sleep(*delay / 2)
	broadcast(map[string]any{"type": "answer_final", "speech_id": speech, "message_ids": ids, "text": text})
	spoke := speak(speech)
	appendRow(entry{Kind: "answer", Speaker: "多多", Text: text, MessageIDs: ids, Unspoken: !spoke})
	log.Printf("answer_final %s", speech)
	turn("idle")
}

func send(c *websocket.Conn, v any) {
	b, _ := json.Marshal(v)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	c.Write(ctx, websocket.MessageText, b)
	cancel()
}

func broadcast(v any) {
	mu.Lock()
	defer mu.Unlock()
	for c := range sockets {
		send(c, v)
	}
}

// live is the /live connection: meta, audio_params (audio=1 only), the rows after `since` (when
// given), ready, then live events. The mock has no capture seat; a hello is ignored. An `audio`
// value other than absent, 0 or 1 is refused with 1008.
func live(w http.ResponseWriter, r *http.Request) {
	c, err := websocket.Accept(w, r, &websocket.AcceptOptions{InsecureSkipVerify: true})
	if err != nil {
		return
	}
	audio := r.URL.Query().Get("audio")
	if audio != "" && audio != "0" && audio != "1" {
		c.Close(websocket.StatusPolicyViolation, "bad audio")
		return
	}
	mu.Lock()
	send(c, map[string]any{"type": "meta", "conn": fmt.Sprintf("mock-%d", time.Now().UnixNano())})
	if audio == "1" {
		send(c, map[string]any{"type": "audio_params", "rate": 16000, "frame_ms": 20})
	}
	if s := r.URL.Query().Get("since"); s != "" {
		if since, err := strconv.ParseInt(s, 10, 64); err == nil {
			for _, e := range rowsAfter(since) {
				send(c, map[string]any{"type": "row", "seq": e.Seq, "row": e})
			}
		}
	}
	send(c, map[string]any{"type": "ready", "seq": lastSeq, "turn": nil, "messages": []any{}, "api": 2})
	sockets[c] = audio == "1"
	n := len(sockets)
	mu.Unlock()
	log.Printf("live socket open (%d) audio=%q", n, audio)
	for {
		if _, _, err := c.Read(context.Background()); err != nil {
			break
		}
	}
	mu.Lock()
	delete(sockets, c)
	mu.Unlock()
	log.Printf("live socket closed")
}
