import os
import secrets
import time
from urllib.parse import urlencode

from flask import Flask, redirect, render_template_string, session
from authlib.integrations.flask_client import OAuth

# HTTP réservé au laboratoire local.
os.environ["AUTHLIB_INSECURE_TRANSPORT"] = "1"
client = os.environ["CLIENT"]
origin = "http://127.0.0.1:" + os.environ["PORT"]
issuer = "http://127.0.0.1:8080/realms/entreprise-lab"
public = issuer + "/protocol/openid-connect"
internal = public.replace("127.0.0.1", "keycloak")
app = Flask(__name__)
app.config.update(SECRET_KEY=secrets.token_bytes(32), SESSION_COOKIE_NAME=client,
                  SESSION_COOKIE_SAMESITE="Lax", SESSION_COOKIE_HTTPONLY=True)
oidc = OAuth(app).register(
    name="iam", client_id=client, issuer=issuer, jwks_uri=internal + "/certs",
    authorize_url=public + "/auth", access_token_url=internal + "/token",
    id_token_signing_alg_values_supported=["RS256"],
    client_kwargs=dict(scope="openid profile", code_challenge_method="S256",
                       token_endpoint_auth_method="none"))
rights = {"utilisateur": {"admin", "manager", "employee"},
          "responsable": {"admin", "manager"}, "administration": {"admin"}}


@app.get("/connexion")
def login():
    session.clear()
    return oidc.authorize_redirect(origin + "/callback")


@app.get("/callback")
def callback():
    claims = oidc.authorize_access_token()["userinfo"]
    session.clear()
    session.update(user=claims["preferred_username"], exp=claims["exp"],
                   roles=sorted(rights["utilisateur"].intersection(claims.get("lab_roles", []))))
    return redirect("/utilisateur")


@app.post("/sortie")
def logout():
    session.clear()
    return redirect(public + "/logout?" + urlencode(dict(
        client_id=client, post_logout_redirect_uri=origin + "/")))


@app.get("/")
@app.get("/<space>")
def page(space=None):
    if space and space not in rights:
        return "Page introuvable", 404
    if session.get("exp", 0) <= time.time():
        session.clear()
        if space:
            return redirect("/connexion")
    allowed = not space or bool(rights[space].intersection(session.get("roles", [])))
    return render_template_string("""
    <!doctype html><html lang="fr"><meta charset="utf-8"><title>Application {{ letter }}</title>
    <style>body{background:#edf3f7;color:#16304a;font:18px system-ui;margin:9vh auto;max-width:760px}
    main{background:white;padding:48px;border-radius:16px;border-top:6px solid #126b80}
    small{letter-spacing:3px;color:#126b80}a,button{display:inline-block;padding:12px 16px;
    background:#16304a;color:white;text-decoration:none;border:0;border-radius:7px;cursor:pointer}
    button{margin-top:30px;background:#edf3f7;color:#16304a}h2{color:{{ '#087257' if ok else '#ac3030' }}}</style>
    <main><small>ENTREPRISE-LAB / KEYCLOAK</small><h1>Application {{ letter }}</h1>
    {% if session.user %}<p>{{ session.user }} · Rôle : {{ session.roles|join(', ') or 'aucun' }}</p>
    {% if space %}<h2>{{ 'Accès autorisé' if ok else 'Accès refusé · 403' }}</h2>
    <p>Espace {{ space }}</p>{% endif %}
    {% for name in spaces %}<a href="/{{ name }}">{{ name|capitalize }}</a> {% endfor %}
    <form method="post" action="/sortie"><button>Déconnexion Keycloak</button></form>
    {% else %}<a href="/connexion">Se connecter avec Keycloak</a>{% endif %}</main></html>
    """, letter=client[-1].upper(), space=space, spaces=rights, ok=allowed), 200 if allowed else 403
