defmodule ConductorWeb do
  @moduledoc """
  The entrypoint for defining your web interface, such
  as controllers, components, channels, and so on.

  This can be used in your application as:

      use ConductorWeb, :controller
      use ConductorWeb, :html

  Each kind has its own `__using__/1` clause, so the call is by name, never built at run time
  (guides/architecture/boundary.md, rules 1, 5 and 6; `Conductor.Check.NoDynamicCall`).

  The definitions below will be executed for every controller,
  component, etc, so keep them short and clean, focused
  on imports, uses and aliases.

  Do NOT define functions inside the quoted expressions
  below. Instead, define additional modules and import
  those modules here.

  The pages (Displays) may call Inputs, Runtime, the Authorizer and the Scope (guides/architecture/boundary.md, rule 7).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Inputs,
      Conductor.Inputs.API,
      Conductor.Runtime,
      Conductor.Authorizer,
      Conductor.Scope
    ],
    exports: [Endpoint, Telemetry]

  @spec static_paths() :: [String.t()]
  def static_paths,
    do: ~w(assets fonts images favicon.ico favicon.svg icon.svg apple-touch-icon.png robots.txt)

  defp router do
    quote do
      use Phoenix.Router, helpers: false

      # Import common connection and controller functions to use in pipelines
      import Plug.Conn
      import Phoenix.Controller
      import Phoenix.LiveView.Router
    end
  end

  defp channel do
    quote do
      use Phoenix.Channel
    end
  end

  defp controller do
    quote do
      use Phoenix.Controller, formats: [:html, :json]

      use Gettext, backend: ConductorWeb.Gettext

      import Plug.Conn

      unquote(verified_routes())
    end
  end

  defp live_view do
    quote do
      use Phoenix.LiveView

      unquote(html_helpers())
    end
  end

  defp live_component do
    quote do
      use Phoenix.LiveComponent

      unquote(html_helpers())
    end
  end

  defp html do
    quote do
      use Phoenix.Component

      # Import convenience functions from controllers
      import Phoenix.Controller,
        only: [get_csrf_token: 0, view_module: 1, view_template: 1]

      # Include general helpers for rendering HTML
      unquote(html_helpers())
    end
  end

  defp html_helpers do
    quote do
      # Translation
      use Gettext, backend: ConductorWeb.Gettext

      # HTML escaping functionality
      import Phoenix.HTML
      # Core UI components
      import ConductorWeb.CoreComponents

      # Common modules used in templates
      alias ConductorWeb.Layouts
      alias Phoenix.LiveView.JS

      # Routes generation with the ~p sigil
      unquote(verified_routes())
    end
  end

  defp verified_routes do
    quote do
      use Phoenix.VerifiedRoutes,
        endpoint: ConductorWeb.Endpoint,
        router: ConductorWeb.Router,
        statics: ConductorWeb.static_paths()
    end
  end

  @doc """
  When used, gives the block of the kind: `:router`, `:controller`, `:live_view`, `:live_component`, `:html`,
  `:verified_routes` or `:channel`.
  """
  defmacro __using__(:router), do: router()
  defmacro __using__(:controller), do: controller()
  defmacro __using__(:live_view), do: live_view()
  defmacro __using__(:live_component), do: live_component()
  defmacro __using__(:html), do: html()
  defmacro __using__(:verified_routes), do: verified_routes()
  defmacro __using__(:channel), do: channel()
end
