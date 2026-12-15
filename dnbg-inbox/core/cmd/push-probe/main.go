// Command push-probe makes the test send of
// https://github.com/dbaggott/dnbg-plugins/issues/304, its first check.
//
//	push-probe <key file> <text>    the phone's token and public key on stdin
package main

import (
	"bufio"
	"context"
	"encoding/base64"
	"fmt"
	"os"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/push"
)

func main() {
	if err := send(os.Args[1], os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Println("Firebase accepted the push")
}

func send(keyFile, text string) error {
	key, err := push.ReadKey(keyFile)
	if err != nil {
		return err
	}
	in := bufio.NewScanner(os.Stdin)
	in.Scan()
	token := in.Text()
	in.Scan()
	public, err := base64.StdEncoding.DecodeString(in.Text())
	if err != nil {
		return err
	}
	sealed, err := push.Seal(public, []byte(text))
	if err != nil {
		return err
	}
	return push.NewFirebase(key).Send(context.Background(), push.Message{Token: token, Data: base64.StdEncoding.EncodeToString(sealed), High: true})
}
