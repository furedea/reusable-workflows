package main

import (
	"strings"
	"testing"

	"github.com/stretchr/testify/assert"
	"pgregory.net/rapid"
)

func TestGreetingWithoutNameGreetsWorld(t *testing.T) {
	t.Parallel()

	assert.Equal(t, "Hello, World!", greeting(""))
}

func TestGreetingKeepsAnyGivenNameRecoverable(t *testing.T) {
	t.Parallel()

	rapid.Check(t, func(t *rapid.T) {
		name := rapid.StringN(1, -1, -1).Draw(t, "name")

		got := greeting(name)

		recovered, isGreeting := strings.CutPrefix(got, "Hello, ")
		recovered, isExclaimed := strings.CutSuffix(recovered, "!")
		assert.True(t, isGreeting && isExclaimed, "greeting %q", got)
		assert.Equal(t, name, recovered)
	})
}
