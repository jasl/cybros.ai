# Inspect an Agent configuration

The agent owns its prompts, models, tools and reusable Presets. Nexus
stores its generic declaration and captures configuration for each accepted execution.

Open **Agents** (`/agents`) in the sidebar and open the ellipsis menu beside the Agent’s status. Choose **Agent configuration**.
This page shows that Agent's saved declaration and its own `system_prompt` and
`summarizer` documents. It remains readable for removed Agents and unavailable
models. It does not inherit the declaring Agent's prompts or assemble a
Workspace-specific request.

If you steward an active Agent, choose **Tool approval** and select **Save tool
approval**. The mode applies to new work that uses the saved declaration. An
application can supply its own mode in an execution's inline declaration or
replace the saved mode when it publishes a new declaration.

To change application settings and presets, use the application's configuration interface. For rho, open
**Settings → Agent Presets** and follow the [Preset guide](../use/agent-presets.md).
Applications publish a whole declaration and both prompt documents through the
[Agent configuration API](../reference/agent-api/profile-configuration.md).
Named Agents have separate declarations published by their declaring application.

An application may supply an identity-free inline declaration for an execution.
Nexus captures the selected value on the existing execution owners. Later
changes to an application's declaration or Preset do not rewrite accepted Run,
Variant, Schedule or declaration-spawned child configuration. Inspect execution
details to see the captured value rather than assuming the current declaration
was used.

The [Platform Agent API](../reference/platform-api/agents.md#read-saved-configuration)
provides the same read projection to tools. Tool assembly remains available to
applications through the [Agent tool assembly API](../reference/agent-api/tool-assembly.md).
