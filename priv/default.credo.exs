# Test files are left out: a test attaches a handler with an anonymous function
# or sends one in a message as a matter of course, and is never hot upgraded.
# Give a check its own `files:` in your .credo.exs to change that.
files = %{excluded: [~r"(^|/)test/"]}

%{
  configs: [
    %{
      name: "default",
      checks: [
        {CredoHotUpgrades.Check.CompileTimeEnv, files: files},
        {CredoHotUpgrades.Check.CompileTimeDefault, files: files},
        {CredoHotUpgrades.Check.ClosureInState, files: files},
        {CredoHotUpgrades.Check.TelemetryLocalHandler, files: files},
        {CredoHotUpgrades.Check.LoggerLocalFilter, files: files},
        {CredoHotUpgrades.Check.ClosureInOptions, files: files},
        {CredoHotUpgrades.Check.OnLoad, files: files},
        {CredoHotUpgrades.Check.LocalReceiveLoop, files: files},
        {CredoHotUpgrades.Check.LocalAcceptLoop, files: files},
        {CredoHotUpgrades.Check.ProcessDictionaryState, files: files},
        {CredoHotUpgrades.Check.ApplicationStartSideEffects, files: files},
        {CredoHotUpgrades.Check.NoNif, files: files},
        {CredoHotUpgrades.Check.SupervisorInitSideEffects, files: files},
        {CredoHotUpgrades.Check.LiveViewClosure, files: files},
        {CredoHotUpgrades.Check.CacheWithoutCodeChange, files: files}
      ]
    }
  ]
}
