"""Administrative registration endpoints for owners and their vehicles."""

from __future__ import annotations

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field

from app.api.deps import require_admin
from app.core.database import connect
from app.services import persons, registrations, vehicles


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


class PersonWithVehicleCreate(BaseModel):
    campus_reference: str = Field(min_length=1, max_length=100)
    display_name: str = Field(min_length=1, max_length=200)
    plate_number: str | None = Field(default=None, max_length=30)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)


class PersonWithVehicleUpdate(BaseModel):
    campus_reference: str | None = Field(default=None, min_length=1, max_length=100)
    display_name: str | None = Field(default=None, min_length=1, max_length=200)
    status: str | None = Field(default=None, pattern=r"^(active|inactive)$")
    vehicle_id: str | None = Field(default=None, max_length=64)
    plate_number: str | None = Field(default=None, max_length=30)
    vehicle_type: str | None = Field(default=None, max_length=100)
    vehicle_model: str | None = Field(default=None, max_length=100)


@router.get("/persons")
def list_persons(user: dict = Depends(require_admin)) -> list[dict]:
    with connect() as connection:
        return persons.list_persons(connection)


@router.get("/persons/{person_id}")
def get_person(person_id: str, user: dict = Depends(require_admin)) -> dict:
    with connect() as connection:
        return registrations.get_registration(connection, person_id)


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


@router.post("/registrations", status_code=status.HTTP_201_CREATED)
def create_registration(
    payload: PersonWithVehicleCreate, user: dict = Depends(require_admin)
) -> dict:
    """Create an owner and an optional vehicle in one transaction."""
    with connect() as connection:
        return registrations.create_registration(
            connection,
            campus_reference=payload.campus_reference,
            display_name=payload.display_name,
            plate_number=payload.plate_number,
            vehicle_type=payload.vehicle_type,
            vehicle_model=payload.vehicle_model,
            actor=user,
        )


@router.patch("/registrations/{person_id}")
def update_registration(
    person_id: str,
    payload: PersonWithVehicleUpdate,
    user: dict = Depends(require_admin),
) -> dict:
    """Update an owner and at most one vehicle in one transaction."""
    changes = payload.model_dump(exclude_unset=True)
    vehicle_id = changes.pop("vehicle_id", None)
    vehicle_changes = {
        key: changes.pop(key)
        for key in ("plate_number", "vehicle_type", "vehicle_model")
        if key in changes
    }
    # A null plate means "leave the plate alone"; null type/model clears them.
    if vehicle_changes.get("plate_number") is None:
        vehicle_changes.pop("plate_number", None)
    with connect() as connection:
        return registrations.update_registration(
            connection,
            person_id,
            person_changes=changes,
            vehicle_id=vehicle_id,
            vehicle_changes=vehicle_changes,
            actor=user,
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
