// Command template-go greets the name given as arguments and serves as the starting point for new Go projects.
package main

import (
	"fmt"
	"os"
	"strings"
)

func main() {
	fmt.Println(greeting(strings.Join(os.Args[1:], " ")))
}

func greeting(name string) string {
	if name == "" {
		name = "World"
	}
	return "Hello, " + name + "!"
}
