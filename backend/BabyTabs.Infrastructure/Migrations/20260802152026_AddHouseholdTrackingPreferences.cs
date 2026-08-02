using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BabyTabs.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class AddHouseholdTrackingPreferences : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "TrackDiaper",
                table: "Households",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<bool>(
                name: "TrackFeed",
                table: "Households",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<bool>(
                name: "TrackSleep",
                table: "Households",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<bool>(
                name: "TrackVitaminD",
                table: "Households",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<bool>(
                name: "VitaminDWarningEnabled",
                table: "Households",
                type: "boolean",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<int>(
                name: "VitaminDWarningHour",
                table: "Households",
                type: "integer",
                nullable: false,
                defaultValue: 14);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "TrackDiaper",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "TrackFeed",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "TrackSleep",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "TrackVitaminD",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "VitaminDWarningEnabled",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "VitaminDWarningHour",
                table: "Households");
        }
    }
}
