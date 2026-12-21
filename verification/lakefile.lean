import Lake
open Lake DSL

package graphinaVerification where
  leanOptions := #[
    ⟨`autoImplicit, false⟩,
    ⟨`relaxedAutoImplicit, false⟩,
    ⟨`warningAsError, true⟩
  ]

require aeneas from git
  "https://github.com/AeneasVerif/aeneas.git" @ "nightly-2026.11.15-1dc8ad3" / "backends/lean"

@[default_target]
lean_lib BfsCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib DfsCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib ConnectedComponentsCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib WeaklyConnectedComponentsCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib StronglyConnectedComponentsCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib BidisCsr where
  srcDir := "extraction/generated"

@[default_target]
lean_lib GraphinaVerification

@[test_driver]
lean_lib Tests

lean_exe export_oracle where
  root := `ExportOracle
