"""Administrative registration endpoints for owners and their vehicles."""

from __future__ import annotations

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field

from app.api.deps import require_admin
from app.core.database import connect
from app.services import persons, vehicles


router = APIRouter(prefix="/admin", tags=["registration"])


class PersonCreate(BaseModel):
    campus_reference: str = Field(min_length=1, max_length=100)
    display_name: str = Field(min_length=1, max_length=200)


class PersonUpdate(BaseModel):
    campus_reference: str | None = Field(default=None, min_length=1, max_length=100)
    display_name: str | None = Field(default=None, min_length=1, max_length=200)
    status: str | None = Field(default=None, pattern=r"^(active|inactive)$")


class VehicleCreate(BaseModel):
    plate_number: str = Field(min_length=1, max_length=30)
    owner_id: str = Field(min_length=1, max_length=64)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)


class VehicleUpdate(BaseModel):
    plate_number: str | None = Field(default=None, min_length=1, max_length=30)
    owner_id: str | None = Field(default=None, min_length=1, max_length=64)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)
    registration_status: str | None = Field(
        default=None, pattern=r"^(active|inactive)$"
    )


@router.get("/persons")
def list_persons(user: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        return persons.list_persons(connection)


@router.post("/persons", status_code=status.HTTP_201_CREATED)
def create_person(payload: PersonCreate, user: dict = Depends(require_admin)) -> dict:
    with connect() as connection:
        return persons.create_person(
            connection,
            campus_reference=payload.campus_reference,
            display_name=payload.display_name,
            actor=user,
        )


@router.patch("/persons/{person_id}")
def update_person(
    person_id: str, payload: PersonUpdate, user: dict = Depends(require_admin)
) -> dict:
    changes = payload.model_dump(exclude_unset=True)
    with connect() as connection:
        return persons.update_person(
            connection, person_id, changes=changes, actor=user
        )


@router.get("/vehicles")
def list_vehicles(user: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        return vehicles.list_vehicles(connection)


@router.post("/vehicles", status_code=status.HTTP_201_CREATED)
def create_vehicle(payload: VehicleCreate, user: dict = Depends(require_admin)) -> dict:
    with connect() as connection:
        return vehicles.create_vehicle(
            connection,
            plate_number=payload.plate_number,
            owner_id=payload.owner_id,
            vehicle_type=payload.vehicle_type,
            vehicle_model=payload.vehicle_model,
            actor=user,
        )


@router.patch("/vehicles/{vehicle_id}")
def update_vehicle(
    vehicle_id: str, payload: VehicleUpdate, user: dict = Depends(require_admin)
) -> dict:
    changes = payload.model_dump(exclude_unset=True)
    with connect() as connection:
        return vehicles.update_vehicle(
            connection, vehicle_id, changes=changes, actor=user
        )