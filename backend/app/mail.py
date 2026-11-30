"""Socle d'envoi e-mail optionnel (digests / alertes).

Par défaut ``MAIL_ENABLED=false`` : les messages sont journalisés (stub)
sans SMTP. Activer via variables d'environnement (voir ``.env.example``).
Les digests périodiques sont documentés hors code (store Project).
"""

from __future__ import annotations

import logging
import smtplib
from email.message import EmailMessage

from .config import get_settings

logger = logging.getLogger("glacetrack.mail")


def send_email(
    to: str | list[str],
    subject: str,
    body_text: str,
    *,
    body_html: str | None = None,
) -> bool:
    """Envoie un e-mail ou journalise un stub. Retourne True si SMTP OK."""
    recipients = [to] if isinstance(to, str) else list(to)
    recipients = [r.strip() for r in recipients if r and r.strip()]
    if not recipients:
        logger.warning("mail: destinataire vide — subject=%s", subject)
        return False

    settings = get_settings()
    if not settings.mail_enabled or not settings.smtp_host:
        logger.info(
            "mail stub (désactivé): to=%s subject=%s\n%s",
            ", ".join(recipients),
            subject,
            body_text[:500],
        )
        return False

    msg = EmailMessage()
    msg["From"] = settings.mail_from
    msg["To"] = ", ".join(recipients)
    msg["Subject"] = subject
    msg.set_content(body_text)
    if body_html:
        msg.add_alternative(body_html, subtype="html")

    try:
        with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=30) as smtp:
            if settings.smtp_tls:
                smtp.starttls()
            if settings.smtp_user:
                smtp.login(settings.smtp_user, settings.smtp_password)
            smtp.send_message(msg)
        logger.info("mail envoyé: to=%s subject=%s", ", ".join(recipients), subject)
        return True
    except Exception:
        logger.exception(
            "mail échec SMTP: to=%s subject=%s", ", ".join(recipients), subject
        )
        return False
