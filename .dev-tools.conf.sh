#!/usr/bin/env bash
# Entwicklungswerkzeuge dieses Projekts im Format von devtools (README, Abschnitt Config file).
# Das Makefile bindet die Datei mit include ein; Bash kann sie sourcen. Deshalb NAME=wert ohne
# Anführungszeichen und ohne Leerzeichen um das =.
# shellcheck disable=SC2034  # vom Makefile gelesen

# DevTools selbst: Das Makefile ruft das einmal je Rechner installierte devtools auf (Starter);
# weicht dessen Version von DEVTOOLS_TAG ab, gibt es an diesen Tag aus DEVTOOLS_SOURCE weiter.
# make setup braucht devtools exec (ab v0.4.0) und eine Config ohne Werkzeug als „nichts zu
# tun“ (ab v0.6.0, DevTools T-47), make build-check braucht devtools build-check (ab v0.8.0,
# DevTools T-50), der Stempel der Abhängigkeiten devtools tstamp samt [project.scripts]
# (ab v0.10.0, DevTools T-60 und T-61) und samt script-files mit dem Inhalt der Starter
# (ab v0.13.0, DevTools T-67).
DEVTOOLS_TAG=v0.13.0+261126.2007.62d3a
DEVTOOLS_SOURCE=git+https://github.com/MikeMitterer/python-devtools.git

# Weitere Werkzeuge gibt es hier nicht: ProjectTools ist dieses Repo selbst, und BashLib kommt
# als Abhängigkeit aus pyproject.toml in die .venv, mit dem Tag nur dort.
