package push

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"sync"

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

// sentCard is a card a phone was sent, with the ids of its buttons.
type sentCard struct {
	ID      string   `json:"id"`
	Buttons []string `json:"buttons"`
}

// phone is a registered phone and the cards it was last sent, in the order in
// which they first appeared.
type phone struct {
	inbox.RegisterRequest
	Sent []sentCard `json:"sent"`
}

// Phones are the registered phones, kept in a file that only this user can
// read.
type Phones struct {
	path string

	mu  sync.Mutex
	all []phone
}

// phonesFile is the file's form.
type phonesFile struct {
	Phones []phone `json:"phones"`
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
	p.all = f.Phones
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

// sent records the cards that r's phone was sent, unless its key has changed
// since.
func (p *Phones) sent(r inbox.RegisterRequest, cards []sentCard) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	i := p.find(r.Phone)
	if i < 0 || !slices.Equal(p.all[i].PublicKey, r.PublicKey) {
		return nil
	}
	p.all[i].Sent = cards
	return p.save()
}

func (p *Phones) list() []phone {
	p.mu.Lock()
	defer p.mu.Unlock()
	return slices.Clone(p.all)
}

// find returns the index of the phone with this id, or -1. The caller holds mu.
func (p *Phones) find(id string) int {
	return slices.IndexFunc(p.all, func(ph phone) bool { return ph.Phone == id })
}

// save replaces the file whole. The caller holds mu.
func (p *Phones) save() error {
	data, err := json.Marshal(phonesFile{p.all})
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
