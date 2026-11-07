#!/bin/sh
set -eu
/app/bin/meidan eval 'Application.load(:meidan); {:ok, _, _} = Ecto.Migrator.with_repo(Meidan.Repo, &Ecto.Migrator.run(&1, :up, all: true))'
exec /app/bin/meidan start
