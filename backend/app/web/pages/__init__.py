from datetime import datetime, timedelta, timezone
from pathlib import Path

from fastapi import APIRouter
from fastapi.templating import Jinja2Templates


LOCAL_TZ = timezone(timedelta(hours=7))

router = APIRouter(include_in_schema=False)
templates = Jinja2Templates(directory=str(Path(__file__).parent.parent / "templates"))


def format_time(value: object) -> str:
    if not value:
        return "—"
    try:
        text = str(value).replace("Z", "+00:00")
        moment = datetime.fromisoformat(text)
        moment = moment.astimezone(LOCAL_TZ)
    except ValueError:
        return str(value)
    return moment.strftime("%d %b %Y %H:%M")


templates.env.filters["localtime"] = format_time