FROM python:3.13-slim
WORKDIR /srv
RUN pip install --no-cache-dir "Flask>=3.1.3,<4" "Authlib>=1.6.9,<2" "requests>=2.32.5,<3" "waitress==3.0.2"
COPY portail.py .
USER 65534
CMD ["waitress-serve", "--listen=0.0.0.0:8000", "portail:app"]
