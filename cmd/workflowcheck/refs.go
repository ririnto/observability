package main

import (
	"fmt"
	"regexp"
	"strings"
)

var releaseTag = regexp.MustCompile(`^v[0-9]+(?:\.[0-9]+){0,2}(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$`)

func checkReleaseRef(path WorkflowRef, uses yamlSource) error {
	if uses.node == nil {
		return nil
	}
	ref := uses.node.Value
	if strings.HasPrefix(ref, "./") || strings.HasPrefix(ref, "docker://") {
		return nil
	}
	if _, tag, ok := strings.Cut(ref, "@"); !ok || !releaseTag.MatchString(tag) {
		return fmt.Errorf("%s:%d: %s: use a versioned release tag such as @v6, not a commit SHA or branch", path, uses.line(), ref)
	}
	return nil
}
