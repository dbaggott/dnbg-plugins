// Package serve answers the inbox's cards and runs its presses over HTTP, for
// a surface on another device. It decides nothing about cards: the list is
// Inbox.Items' and a press is Inbox.Act's.
package serve

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/config"
	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/herdr"
	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/push"
)

// Port is the localhost port the server listens on. install-inbox.sh
// publishes it.
const Port = 8737

// The request headers the server checks. Tailscale Serve sets LoginHeader
// and strips any copy the caller sent.
const (
	LoginHeader  = "Tailscale-User-Login"
	ClientHeader = "Dnbg-Inbox-Client"
)

const (
	// listInterval is how often the list is recomputed when nothing asks for
	// it: nothing announces a change in GitHub's facts.
	listInterval = time.Minute
	// listTimeout bounds one recompute, so that a Herdr that hangs fails the
	// list instead of leaving an old one served as current. It is well past
	// inbox.FactsTimeout.
	listTimeout = 30 * time.Second
	// turnDelay is how long an agent may take to start its turn after a press
	// that types into its terminal.
	turnDelay = time.Second
	// retryDelay is the wait before following Herdr's events again, or listing
	// the cards again after a failure.
	retryDelay = 5 * time.Second
	// pressTimeout ends a press that hangs. It is far longer than a merge
	// takes, and shorter than the time install-inbox.sh has launchd allow a
	// stopping server, so that its client still gets an answer.
	pressTimeout = 4 * time.Minute
	// readTimeout bounds how long a client may take to send a request.
	readTimeout = 10 * time.Second
	// maxBody bounds a request's JSON body.
	maxBody = 256 << 10
)

// Server keeps the list of cards up to date and answers requests from it.
type Server struct {
	inbox  *inbox.Inbox
	events herdr.Streamer
	access config.Server
	now    func() time.Time
	log    *slog.Logger
	// pusher is told of every list, and of each phone that registers.
	pusher *push.Pusher

	// wake holds at most one pending recompute.
	wake chan struct{}

	// revised is the last list that got a revision of its own, as JSON without
	// it, and revision that one. Only recompute uses them.
	revised  []byte
	revision int64

	mu      sync.Mutex
	list    inbox.ItemList
	listErr error
	// presses are the ones the list does not reflect yet.
	presses  map[*press]bool
	stopping bool
}

// press is one press, and whether a list begun now would reflect it.
type press struct {
	inbox.Press
	settled bool
}

// New returns the server for in, which follows events and answers only the
// requests access allows. It refuses an access with a part missing. Run runs
// pusher too.
func New(in *inbox.Inbox, events herdr.Streamer, access config.Server, pusher *push.Pusher, now func() time.Time, log *slog.Logger) (*Server, error) {
	if access.Login == "" || access.Host == "" {
		return nil, errors.New("no operator's Tailscale login and machine name are recorded; run dnbg-inbox/install-inbox.sh --serve")
	}
	return &Server{
		inbox: in, events: events, access: access, pusher: pusher, now: now, log: log,
		wake:    make(chan struct{}, 1),
		listErr: errors.New("the first list is not ready yet"),
		presses: map[*press]bool{},
	}, nil
}

// Listen opens port on the loopback address, which only this machine, and so
// Tailscale Serve, can reach.
func Listen(port int) (net.Listener, error) {
	return net.Listen("tcp", net.JoinHostPort("127.0.0.1", fmt.Sprint(port)))
}

// Run serves on l until ctx ends, then takes no new press and returns once the
// running ones have finished and been answered.
func (s *Server) Run(ctx context.Context, l net.Listener) error {
	work, cancel := context.WithCancel(ctx)
	var wg sync.WaitGroup
	defer wg.Wait()
	defer cancel()
	wg.Go(func() { s.keepList(work) })
	wg.Go(func() { s.follow(work) })
	wg.Go(func() { s.pusher.Run(work) })

	srv := &http.Server{Handler: s, ReadTimeout: readTimeout, ErrorLog: slog.NewLogLogger(s.log.Handler(), slog.LevelInfo)}
	served := make(chan error, 1)
	go func() { served <- srv.Serve(l) }()
	select {
	case err := <-served:
		return err
	case <-ctx.Done():
	}
	s.mu.Lock()
	s.stopping = true
	s.mu.Unlock()
	return srv.Shutdown(context.WithoutCancel(ctx))
}

// keepList recomputes the list at start, at each wake, every listInterval, and
// soon after a recompute that failed, until ctx ends. A wake during a recompute causes one more after it.
func (s *Server) keepList(ctx context.Context) {
	tick := time.NewTicker(listInterval)
	defer tick.Stop()
	for {
		var retry <-chan time.Time
		if !s.recompute(ctx) {
			retry = time.After(retryDelay)
		}
		select {
		case <-ctx.Done():
			return
		case <-s.wake:
		case <-tick.C:
		case <-retry:
		}
	}
}

// changed asks for a recompute.
func (s *Server) changed() {
	select {
	case s.wake <- struct{}{}:
	default:
	}
}

// follow asks for a recompute at every change Herdr reports, starting its
// event stream again whenever it ends, until ctx ends.
func (s *Server) follow(ctx context.Context) {
	last := ""
	for {
		err := herdr.Watch(ctx, s.events, s.changed)
		if ctx.Err() != nil {
			return
		}
		if why := fmt.Sprint(err); why != last {
			s.log.Info("Herdr's event stream ended; starting it again", "error", why)
			last = why
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(retryDelay):
		}
	}
}

// recompute lists the cards again, and reports whether it could.
func (s *Server) recompute(ctx context.Context) bool {
	s.mu.Lock()
	var reflected []*press
	for p := range s.presses {
		if p.settled {
			reflected = append(reflected, p)
		}
	}
	s.mu.Unlock()

	reading, cancel := context.WithTimeout(ctx, listTimeout)
	defer cancel()
	items, unread, err := s.inbox.Items(reading, s.now().UnixMilli())
	// Out of time, Items skips the terminals it did not reach.
	if err == nil {
		err = reading.Err()
	}
	if ctx.Err() != nil {
		return false
	}
	for _, u := range unread {
		s.log.Info("could not read a terminal", "error", u)
	}
	list := inbox.NewItemList(items, unread)
	if err == nil {
		s.revise(&list)
	}
	s.serveList(list, err, reflected)
	// After it is served, so that a phone that a push makes read the list gets
	// this one or a newer.
	if err == nil && list.Revision != 0 {
		s.pusher.Listed(list)
	}
	return err == nil
}

// revise gives l its revision: the last list's when the two are equal, and
// otherwise the next. When that can't be saved, l has none.
func (s *Server) revise(l *inbox.ItemList) {
	data, err := json.Marshal(l)
	if err == nil && !bytes.Equal(data, s.revised) {
		var next int64
		if next, err = s.pusher.NextRevision(); err == nil {
			s.revised, s.revision = data, next
		}
	}
	if err != nil {
		s.log.Warn("could not save the list's revision, so phones are sent nothing until the next list", "error", err)
		return
	}
	l.Revision = s.revision
}

// serveList makes list, or err, what the server answers. The list reflects the
// presses reflected.
func (s *Server) serveList(list inbox.ItemList, err error, reflected []*press) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err != nil && (s.listErr == nil || s.listErr.Error() != err.Error()) {
		s.log.Warn("could not list the cards", "error", err)
	}
	s.list, s.listErr = list, err
	if err == nil {
		for _, p := range reflected {
			delete(s.presses, p)
		}
	}
}

// ServeHTTP answers a request from the operator's own app, and refuses any
// other.
func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if err := s.allowed(r); err != nil {
		fail(w, http.StatusForbidden, err)
		return
	}
	switch r.Method + " " + r.URL.Path {
	case "GET /v1/cards":
		s.cards(w)
	case "POST /v1/act":
		s.act(w, r)
	case "POST /v1/register":
		s.register(w, r)
	case "POST /v1/unregister":
		s.unregister(w, r)
	default:
		fail(w, http.StatusNotFound, fmt.Errorf("no request %s %s", r.Method, r.URL.Path))
	}
}

// allowed reports why r may not be answered, if it may not. A web page in the
// operator's browser carries their login too; it cannot add ClientHeader
// without a permission this server never gives, and a page that points its own
// name at this machine has the wrong Host.
func (s *Server) allowed(r *http.Request) error {
	host := r.Host
	if h, _, err := net.SplitHostPort(host); err == nil {
		host = h
	}
	switch {
	case r.Header.Get(LoginHeader) != s.access.Login:
		return errors.New("refused: not the operator's Tailscale login")
	case !strings.EqualFold(host, s.access.Host):
		return errors.New("refused: not this machine's tailnet name")
	case len(r.Header.Values(ClientHeader)) == 0:
		return errors.New("refused: no " + ClientHeader + " header")
	}
	return nil
}

func (s *Server) cards(w http.ResponseWriter) {
	s.mu.Lock()
	list := s.list
	list.Pressed = s.pressed()
	err := s.listErr
	s.mu.Unlock()
	if err != nil {
		fail(w, http.StatusServiceUnavailable, err)
		return
	}
	answer(w, http.StatusOK, list)
}

// pressed returns the ids of the cards with a press the list does not reflect
// yet, the pressed card's own even when the list no longer has it. The caller
// holds mu.
func (s *Server) pressed() []string {
	ids := map[string]bool{}
	for p := range s.presses {
		ids[p.ItemID] = true
		for _, it := range s.list.Items {
			if p.Covers(it) {
				ids[it.ID] = true
			}
		}
	}
	return slices.Sorted(maps.Keys(ids))
}

func (s *Server) act(w http.ResponseWriter, r *http.Request) {
	var req inbox.ActRequest
	var p inbox.Press
	err := readBody(w, r, &req)
	if err == nil {
		p, err = req.Press()
	}
	if err != nil {
		fail(w, http.StatusBadRequest, err)
		return
	}
	pr := &press{Press: p}
	if !s.begin(pr) {
		fail(w, http.StatusServiceUnavailable, errors.New("the server is stopping; nothing was pressed"))
		return
	}
	defer s.end(pr)
	// A phone that loses signal must not stop a press halfway.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), pressTimeout)
	defer cancel()
	res := s.inbox.Act(ctx, p, s.now())
	status := http.StatusOK
	if res.Result == inbox.ResultError {
		status = http.StatusInternalServerError
	}
	answer(w, status, res)
}

// begin records that p is running, unless the server is stopping.
func (s *Server) begin(p *press) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.stopping {
		return false
	}
	s.presses[p] = true
	return true
}

// end settles p, which has ended, once a list can reflect it: at once, or
// after turnDelay when its agent has yet to start a turn.
func (s *Server) end(p *press) {
	if p.StartsTurn() {
		time.AfterFunc(turnDelay, func() { s.settle(p) })
		return
	}
	s.settle(p)
}

func (s *Server) settle(p *press) {
	s.mu.Lock()
	p.settled = true
	s.mu.Unlock()
	s.changed()
}

func (s *Server) register(w http.ResponseWriter, r *http.Request) {
	var req inbox.RegisterRequest
	err := readBody(w, r, &req)
	if err == nil {
		err = push.Check(req)
	}
	if err != nil {
		fail(w, http.StatusBadRequest, err)
		return
	}
	s.registered(w, s.pusher.Register(req))
}

func (s *Server) unregister(w http.ResponseWriter, r *http.Request) {
	var req inbox.UnregisterRequest
	if err := readBody(w, r, &req); err != nil {
		fail(w, http.StatusBadRequest, err)
		return
	}
	s.registered(w, s.pusher.Unregister(req.Phone))
}

// registered answers a phone's registration or its end, which failed with err
// if that is set.
func (s *Server) registered(w http.ResponseWriter, err error) {
	if err != nil {
		s.log.Warn("could not save the registered phones", "error", err)
		fail(w, http.StatusInternalServerError, err)
		return
	}
	answer(w, http.StatusOK, inbox.ActResult{Version: inbox.ProtocolVersion, Result: inbox.ResultOK})
}

// readBody reads r's body, one JSON value, into v.
func readBody(w http.ResponseWriter, r *http.Request, v any) error {
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBody))
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		return fmt.Errorf("the request is not valid: %w", err)
	}
	if _, err := dec.Token(); !errors.Is(err, io.EOF) {
		return errors.New("the request is not valid: more than one JSON value")
	}
	return nil
}

// fail answers a request that was refused or failed, in the one form every
// failure has.
func fail(w http.ResponseWriter, status int, err error) {
	answer(w, status, inbox.Failed(err))
}

// answer ignores a write error: the client is gone, and what it asked for is
// done.
func answer(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = inbox.WriteJSON(w, v)
}
