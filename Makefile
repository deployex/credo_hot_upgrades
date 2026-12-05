.PHONY: release

# Tags the current commit as a release and pushes the tag.
#
# Usage: make release VERSION=1.0.0
#
# Creates an annotated tag vX.Y.Z on the current commit and pushes it. Unlike
# a GitHub Action's own releases (see deployex/rollout-guard), a Hex package
# has no floating major tag to move: consumers pin a version range in
# mix.exs and resolve it through Hex, never through git, so the tag here is
# a human-readable marker for the commit a release was cut from, not
# something any consumer resolves against.
release:
	@if [ -z "$(VERSION)" ]; then \
		echo "Usage: make release VERSION=X.Y.Z"; \
		exit 1; \
	fi
	@case "$(VERSION)" in \
		*.*.*) ;; \
		*) echo "VERSION must be a full semver (X.Y.Z), got: $(VERSION)"; exit 1 ;; \
	esac
	@git tag -a "v$(VERSION)" -m "v$(VERSION)"; \
	git push origin "v$(VERSION)"; \
	echo "Tagged and pushed v$(VERSION)."
