package push

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"sync"
	"time"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// Check reports why r can't be registered, if it can't.
func Check(r inbox.RegisterRequest) error {
	if r.Phone == "" || r.Token == "" {
		return errors.New("the registration lacks the phone's id or push token")
	}
	_, err := Seal(r.PublicKey, nil)
	return err
}

// sentCard is a card a phone was sent.
type sentCard struct {
	// Brought reports that a send of the card succeeded.
	Brought bool `json:"brought"`
	// Unanswered reports that a send of the card began and has not succeeded,
	// so the phone may have it, with other buttons than Buttons.
	Unanswered bool `json:"unanswered"`
	// Buttons are the ids of its buttons at the last send that succeeded.
	Buttons []string `json:"buttons"`
}

// phone is a registered phone and the cards it was sent that are not known to
// be gone from it, by id.
type phone struct {
	inbox.RegisterRequest
	Cards map[string]sentCard `json:"cards"`
}

// Phones are the registered phones and the last revision of this machine's
// list, kept in a file that only this user can read.
type Phones struct {
	path string

	mu       sync.Mutex
	all      []phone
	revision int64
}

// phonesFile is the file's form.
type phonesFile struct {
	Phones   []phone `json:"phones"`
	Revision int64   `json:"revision"`
}

// OpenPhones returns the phones kept in the file at path, none when there is
// no file. With an error it returns none, and the app registers its phone
// again when it is next opened.
func OpenPhones(path string) (*Phones, error) {
	p := &Phones{path: path}
	data, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return p, nil
	}
	if err != nil {
		return p, err
	}
	var f phonesFile
	if err := json.Unmarshal(data, &f); err != nil {
		return p, fmt.Errorf("%s: %w", path, err)
	}
	p.all, p.revision = f.Phones, f.Revision
	return p, nil
}

// Register adds r's phone, or replaces it. A phone that keeps its key still
// has the cards it was sent.
func (p *Phones) Register(r inbox.RegisterRequest) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	i := p.find(r.Phone)
	switch {
	case i < 0:
		p.all = append(p.all, phone{RegisterRequest: r})
	case !slices.Equal(p.all[i].PublicKey, r.PublicKey):
		p.all[i] = phone{RegisterRequest: r}
	case p.all[i].Token == r.Token:
		return nil
	default:
		p.all[i].Token = r.Token
	}
	return p.save()
}

// Unregister drops the phone with this id, if there is one.
func (p *Phones) Unregister(id string) error {
	return p.drop(func(ph phone) bool { return ph.Phone == id })
}

// dropToken drops the phone with this push token, unless it has registered
// with another since.
func (p *Phones) dropToken(token string) error {
	return p.drop(func(ph phone) bool { return ph.Token == token })
}

func (p *Phones) drop(which func(phone) bool) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	before := len(p.all)
	p.all = slices.DeleteFunc(p.all, which)
	if len(p.all) == before {
		return nil
	}
	return p.save()
}

// update changes the record of the cards that r's phone was sent, unless its
// key has changed since.
func (p *Phones) update(r inbox.RegisterRequest, change func(cards map[string]sentCard)) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	i := p.find(r.Phone)
	if i < 0 || !slices.Equal(p.all[i].PublicKey, r.PublicKey) {
		return nil
	}
	if p.all[i].Cards == nil {
		p.all[i].Cards = map[string]sentCard{}
	}
	change(p.all[i].Cards)
	return p.save()
}

// nextRevision returns a revision larger than every earlier one, once it is
// saved. The time keeps it growing when the file was lost, and the last one
// when the clock was set back.
func (p *Phones) nextRevision(now time.Time) (int64, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.revision = max(p.revision+1, now.UnixMilli())
	return p.revision, p.save()
}

func (p *Phones) list() []phone {
	p.mu.Lock()
	defer p.mu.Unlock()
	all := slices.Clone(p.all)
	for i := range all {
		all[i].Cards = maps.Clone(all[i].Cards)
	}
	return all
}

// find returns the index of the phone with this id, or -1. The caller holds mu.
func (p *Phones) find(id string) int {
	return slices.IndexFunc(p.all, func(ph phone) bool { return ph.Phone == id })
}

// save replaces the file whole. The caller holds mu.
func (p *Phones) save() error {
	data, err := json.Marshal(phonesFile{p.all, p.revision})
	if err != nil {
		return err
	}
	dir := filepath.Dir(p.path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	// CreateTemp's file is readable by this user only.
	next, err := os.CreateTemp(dir, filepath.Base(p.path)+".*")
	if err != nil {
		return err
	}
	_, err = next.Write(data)
	if err = errors.Join(err, next.Close()); err == nil {
		err = os.Rename(next.Name(), p.path)
	}
	if err != nil {
		os.Remove(next.Name())
	}
	return err
}
