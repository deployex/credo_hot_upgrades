%{
  configs: [
    %{
      name: "default",
      checks: [
        {CredoHotUpgrades.Check.CompileTimeEnv, []},
        {CredoHotUpgrades.Check.ClosureInState, []},
        {CredoHotUpgrades.Check.TelemetryLocalHandler, []},
        {CredoHotUpgrades.Check.LoggerLocalFilter, []},
        {CredoHotUpgrades.Check.ClosureInOptions, []},
        {CredoHotUpgrades.Check.OnLoad, []},
        {CredoHotUpgrades.Check.LocalReceiveLoop, []},
        {CredoHotUpgrades.Check.LocalAcceptLoop, []},
        {CredoHotUpgrades.Check.ProcessDictionaryState, []},
        {CredoHotUpgrades.Check.ApplicationStartSideEffects, []},
        {CredoHotUpgrades.Check.NoNif, []},
        {CredoHotUpgrades.Check.SupervisorInitSideEffects, []},
        {CredoHotUpgrades.Check.LiveViewClosure, []},
        {CredoHotUpgrades.Check.CacheWithoutCodeChange, []}
      ]
    }
  ]
}
