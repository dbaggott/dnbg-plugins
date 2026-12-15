package push

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"os"
	"testing"

	"github.com/tink-crypto/tink-go/v2/hybrid"
	"github.com/tink-crypto/tink-go/v2/insecurecleartextkeyset"
	"github.com/tink-crypto/tink-go/v2/keyset"
)

// sealedExample is a push sealed here, with the private key that opens it. The
// app's tests open the same file.
type sealedExample struct {
	PrivateKey []byte `json:"private_key"`
	Sealed     []byte `json:"sealed"`
	Holds      string `json:"holds"`
}

const sealedFile = "../../protocol/examples/sealed/push.json"

func open(t *testing.T, private *keyset.Handle, sealed []byte) ([]byte, error) {
	t.Helper()
	dec, err := hybrid.NewHybridDecrypt(private)
	if err != nil {
		t.Fatal(err)
	}
	return dec.Decrypt(sealed, []byte(sealContext))
}

func newPhone(t *testing.T) (private *keyset.Handle, public []byte) {
	t.Helper()
	private, err := keyset.NewHandle(hybrid.DHKEM_X25519_HKDF_SHA256_HKDF_SHA256_AES_128_GCM_Key_Template())
	if err != nil {
		t.Fatal(err)
	}
	handle, err := private.Public()
	if err != nil {
		t.Fatal(err)
	}
	var b bytes.Buffer
	if err := handle.WriteWithNoSecrets(keyset.NewBinaryWriter(&b)); err != nil {
		t.Fatal(err)
	}
	return private, b.Bytes()
}

// UPDATE_SEALED=1 writes the example again, with a new key.
func TestSealedExample(t *testing.T) {
	if os.Getenv("UPDATE_SEALED") != "" {
		private, public := newPhone(t)
		sealed, err := Seal(public, []byte("A push from Go"))
		if err != nil {
			t.Fatal(err)
		}
		var key bytes.Buffer
		if err := insecurecleartextkeyset.Write(private, keyset.NewBinaryWriter(&key)); err != nil {
			t.Fatal(err)
		}
		data, _ := json.MarshalIndent(sealedExample{key.Bytes(), sealed, "A push from Go"}, "", "  ")
		if err := os.WriteFile(sealedFile, append(data, '\n'), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	data, err := os.ReadFile(sealedFile)
	if err != nil {
		t.Fatal(err)
	}
	var ex sealedExample
	if err := json.Unmarshal(data, &ex); err != nil {
		t.Fatal(err)
	}
	private, err := insecurecleartextkeyset.Read(keyset.NewBinaryReader(bytes.NewReader(ex.PrivateKey)))
	if err != nil {
		t.Fatal(err)
	}
	plain, err := open(t, private, ex.Sealed)
	if err != nil || string(plain) != ex.Holds {
		t.Errorf("the example opens to %q, %v", plain, err)
	}
}

func TestOnlyThePhoneOpensWhatWasSealedForIt(t *testing.T) {
	private, public := newPhone(t)
	other, _ := newPhone(t)
	text := []byte("Merge the parser?")
	sealed, err := Seal(public, text)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(sealed, text) || bytes.Contains([]byte(base64.StdEncoding.EncodeToString(sealed)), []byte(base64.StdEncoding.EncodeToString(text))) {
		t.Error("the sealed push shows its text")
	}
	if got, err := open(t, private, sealed); err != nil || !bytes.Equal(got, text) {
		t.Errorf("the phone reads %q, %v", got, err)
	}
	if _, err := open(t, other, sealed); err == nil {
		t.Error("another phone's key opens it")
	}
}
