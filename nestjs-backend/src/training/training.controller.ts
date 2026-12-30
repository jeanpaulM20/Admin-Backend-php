import { Controller, Get, Post, Put, Delete, Param, Body, Query, Res, ParseIntPipe, ForbiddenException, BadRequestException } from '@nestjs/common';
import { Response } from 'express';
import { TrainingService } from './training.service';
import { IcalService } from './ical.service';
import { Training } from '../entities/training.entity';
import { CurrentTrainer } from '../auth/decorators/current-user.decorator';
import { CurrentClient } from '../auth/decorators/current-user.decorator';
import { Trainer } from '../entities/trainer.entity';
import { Client } from '../entities/client.entity';

@Controller('api/training')
export class TrainingController {
  constructor(
    private readonly service: TrainingService,
    private readonly icalService: IcalService,
  ) {}

  @Get()
  findAll(
    @CurrentClient() client: Client,
    @CurrentTrainer() trainer: Trainer,
    @Query('client_id') clientId?: number,
    @Query('trainer_id') trainerId?: number,
    @Query('date_from') dateFrom?: string,
    @Query('date_to') dateTo?: string,
  ) {
    // Clients only see their own trainings
    if (client) return this.service.findAll(client.id, undefined, dateFrom, dateTo);
    return this.service.findAll(clientId, trainerId ?? trainer?.id, dateFrom, dateTo);
  }

  // ── iCal download ────────────────────────────────────────────────────────
  // Auth via query param is supported: GET /api/training/:id/ical?token=...
  @Get(':id/ical')
  async getIcal(
    @CurrentClient() client: Client,
    @CurrentTrainer() trainer: Trainer,
    @Param('id', ParseIntPipe) id: number,
    @Res() res: Response,
  ) {
    const ical = await this.icalService.generateIcal(id, {
      clientId: client?.id,
      trainerId: trainer?.id,
    });
    res.set({
      'Content-Type': 'text/calendar; charset=utf-8',
      'Content-Disposition': `attachment; filename="training-${id}.ics"`,
    });
    res.send(ical);
  }

  @Get(':id')
  findOne(
    @Param('id', ParseIntPipe) id: number,
    @CurrentClient() client: Client,
    @CurrentTrainer() trainer: Trainer,
  ) {
    // Kunden sehen nur eigene Termine; ohne Kunden- oder Trainer-Sitzung nichts
    if (!client && !trainer) throw new ForbiddenException('Kein Zugriff auf diesen Termin.');
    return this.service.findOne(id, false, client ? client.id : undefined);
  }

  @Post()
  create(
    @CurrentTrainer() trainer: Trainer,
    @Body() body: any,
  ) {
    if (!trainer) throw new ForbiddenException('Nur Trainer können Trainings erstellen');
    return this.service.createByTrainerSafe(trainer.id, body);
  }

  /**
   * Convenience endpoint: schedule a training plan for a client at a specific date/time.
   * Same validation as POST / but explicitly requires training_plan_id.
   */
  @Post('schedule-plan')
  schedulePlan(
    @CurrentTrainer() trainer: Trainer,
    @Body() body: any,
  ) {
    if (!trainer) throw new ForbiddenException('Nur Trainer können Trainings planen');
    if (!body?.training_plan_id && !body?.trainingPlanId) {
      throw new BadRequestException('training_plan_id ist erforderlich');
    }
    return this.service.createByTrainerSafe(trainer.id, body);
  }

  @Put(':id')
  update(
    @CurrentTrainer() trainer: Trainer,
    @Param('id', ParseIntPipe) id: number,
    @Body() body: Partial<Training>,
  ) {
    if (!trainer) throw new ForbiddenException('Nur Trainer können Trainings bearbeiten');
    return this.service.update(trainer.id, id, body);
  }

  @Post(':id/cancel')
  cancel(
    @CurrentTrainer() trainer: Trainer,
    @Param('id', ParseIntPipe) id: number,
  ) {
    if (!trainer) throw new ForbiddenException('Nur Trainer können Trainings absagen');
    return this.service.cancel(trainer.id, id);
  }

  @Delete(':id')
  remove(
    @CurrentTrainer() trainer: Trainer,
    @Param('id', ParseIntPipe) id: number,
  ) {
    if (!trainer) throw new ForbiddenException('Nur Trainer können Trainings löschen');
    return this.service.remove(trainer.id, id);
  }
}
