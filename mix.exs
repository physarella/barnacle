defmodule Barnacle.MixProject do
  use Mix.Project

  @version "0.1.0"

  def project do
    env = Mix.env()

    [
      app: :zig_barnacle,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: env == :prod,
      elixirc_paths: elixirc_paths(env),
      compilers: compilers(env),
      barnacle: barnacle_nifs(env),
      deps: deps(),
      source_url: "https://github.com/physarella/barnacle",
      docs: [
        main: "readme",
        source_ref: "v#{@version}",
        extras: ["README.md", "LICENSE"]
      ],
      package: [
        name: :zig_barnacle,
        description: "Zig-first BEAM NIF toolkit (Mix compiler, generator, and cement Zig runtime)",
        licenses: ["MIT"],
        files: ~w(lib mix.exs LICENSE README.md build.zig build.zig.zon src),
        links: %{
          "GitHub" => "https://github.com/physarella/barnacle"
        }
      ]
    ]
  end

  def application do
    [extra_applications: [:logger, :inets, :ssl, :public_key, :crypto]]
  end

  defp deps do
    [
      {:ex_doc, "~> 0.37", only: :dev, runtime: false}
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "examples"]
  defp elixirc_paths(_), do: ["lib"]

  # Run :barnacle after :elixir in :test so Mix.Tasks.Compile.Barnacle is compiled first.
  defp compilers(:test), do: Mix.compilers() ++ [:barnacle]
  defp compilers(_), do: Mix.compilers()

  defp barnacle_nifs(:test), do: [showcase: [path: ".", step: "examples"]]
  defp barnacle_nifs(_), do: []
end
