alias Durc.Test.Repo

Application.put_env(:durc, Repo, database: ":memory:", pool_size: 1, log: false)

{:ok, _} = Repo.start_link()

Repo.query!("CREATE TABLE orgs (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT)")

Repo.query!("""
CREATE TABLE files (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT,
  label TEXT,
  size INTEGER,
  parent_id INTEGER,
  org_id INTEGER,
  deleted_at TEXT
)
""")

ExUnit.start()
